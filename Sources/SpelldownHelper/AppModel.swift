import AppKit
import AVFoundation
import ImageIO
import SpelldownCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    struct CameraChoice: Identifiable, Hashable {
        var id: String
        var name: String
    }

    @Published var snapshot = Snapshot()
    @Published var cameras: [CameraChoice] = []
    @Published var cameraID = "" {
        didSet { if cameraID != oldValue { selectCamera() } }
    }
    @Published var mirror = MirrorMode.auto {
        didSet { pipeline.setMirror(mirror) }
    }
    @Published var permissionDenied = false
    /// False after "Stop camera", until "Start camera".
    @Published private(set) var cameraOn = true
    @Published var errorMessage: String?

    let preview = PreviewNSView()

    private let pipeline = Pipeline()
    private let camera = Camera()
    private let gate = CameraGate()
    private var started = false
    /// True while an opened image is on screen; camera frames are then not drawn.
    private var holdingStill = false
    private var stillImage: CGImage?
    private let framePending = FrameGate()
    private let savedCameraKey = "cameraID"

    func start() {
        guard !started else { return }
        started = true

        pipeline.onSnapshot = { [weak self] snapshot in
            DispatchQueue.main.async { self?.receive(snapshot) }
        }
        pipeline.onError = { [weak self] message in
            DispatchQueue.main.async { self?.errorMessage = message }
        }
        pipeline.load()

        let pipeline = pipeline
        let pending = framePending
        let gate = gate
        camera.onFrame = { [weak self] image in
            guard let ticket = gate.ticket() else { return }
            pipeline.submit(image) { gate.isCurrent(ticket) }
            // Never queue up preview frames behind a busy main thread.
            guard pending.enter() else { return }
            DispatchQueue.main.async {
                pending.leave()
                guard let self, !self.holdingStill, gate.isCurrent(ticket) else { return }
                self.preview.show(image)
            }
        }

        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshCameras() }
            }
        }
        #if DEBUG
        // Screenshot runs never touch the camera, so nothing real can end up in a picture.
        if DevSnapshot.isRequested {
            DevSnapshot.run(model: self)
            return
        }
        #endif
        requestCamera()
    }

    private func requestCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            refreshCameras()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.refreshCameras() } else { self?.permissionDenied = true }
                }
            }
        default:
            permissionDenied = true
        }
    }

    private func refreshCameras() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        cameras = Camera.devices().map { CameraChoice(id: $0.uniqueID, name: $0.localizedName) }
        if cameras.contains(where: { $0.id == cameraID }) { return }
        let saved = UserDefaults.standard.string(forKey: savedCameraKey)
        // Built-in first by default (discovery order).
        cameraID = cameras.first { $0.id == saved }?.id ?? cameras.first?.id ?? ""
        if cameras.isEmpty { errorMessage = "No camera found. You can still use Open image…" }
    }

    /// The only place the camera is turned on; it does nothing while the user has it stopped.
    private func selectCamera() {
        guard !cameraID.isEmpty, let ticket = gate.ticket() else { return }
        errorMessage = nil
        let gate = gate
        camera.use(deviceID: cameraID) { [weak self] problem in
            DispatchQueue.main.async {
                if gate.isCurrent(ticket) { self?.errorMessage = problem }
            }
        }
    }

    var canToggleCamera: Bool { !permissionDenied && !cameraID.isEmpty }

    func toggleCamera() {
        if cameraOn { stopCamera() } else { startCamera() }
    }

    private func stopCamera() {
        gate.stop()
        cameraOn = false
        errorMessage = nil
        camera.stop()
        if !holdingStill { preview.clear() }
        pipeline.cameraStopped()
    }

    private func startCamera() {
        gate.start()
        cameraOn = true
        selectCamera()
    }

    /// Only an explicit pick is remembered, not an automatic fallback.
    func userPicked(camera id: String) {
        cameraID = id
        UserDefaults.standard.set(id, forKey: savedCameraKey)
    }

    private func receive(_ new: Snapshot) {
        holdingStill = new.showingStill
        if new.showingStill, let stillImage {
            preview.show(stillImage)
        } else if !cameraOn {
            // An opened image was just closed; there is no live picture to replace it.
            preview.clear()
        }
        preview.show(outlines: new.outlines)
        snapshot = new
    }

    func newGame() { pipeline.newGame() }

    func backToCamera() { pipeline.newGame() }

    func correct(box: Int, row: Int, column: Int, tile: Tile) {
        pipeline.correct(box: box, row: row, column: column, tile: tile)
    }

    func forgetLearnedWords() {
        pipeline.learnedCount { [weak self] count in
            DispatchQueue.main.async { self?.confirmForget(count) }
        }
    }

    private func confirmForget(_ count: Int) {
        let alert = NSAlert()
        alert.messageText = count == 0 ? "No learned words yet"
            : "Forget \(count) learned \(count == 1 ? "word" : "words")?"
        alert.informativeText = count == 0
            ? "Words solved in front of the camera are remembered on this Mac and ranked higher."
            : "They stop being ranked higher. This cannot be undone."
        if count > 0 {
            alert.addButton(withTitle: "Forget").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
        }
        if alert.runModal() == .alertFirstButtonReturn && count > 0 { pipeline.forgetLearned() }
    }

    func openImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    func open(_ url: URL) {
        guard let image = Self.loadImage(url) else {
            errorMessage = "Could not open that image."
            return
        }
        errorMessage = nil
        stillImage = image
        holdingStill = true
        preview.show(image)
        preview.show(outlines: [])
        pipeline.open(image)
    }

    /// Full size, with the EXIF orientation applied.
    private static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Lets one preview frame at a time wait for the main thread.
final class FrameGate: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = false

    func enter() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if pending { return false }
        pending = true
        return true
    }

    func leave() {
        lock.lock()
        pending = false
        lock.unlock()
    }
}
