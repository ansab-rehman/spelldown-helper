#if DEBUG
import AppKit

/// Developer tool for the README pictures, compiled into debug builds only.
/// Opens an image, saves the app's own window as a PNG and quits.
///
/// - `SPELLDOWN_SNAPSHOT_IMAGE`: the picture to open (same path as "Open image…")
/// - `SPELLDOWN_SNAPSHOT_OUT`: where to write the PNG
/// - `SPELLDOWN_SNAPSHOT_CLICK`: optional "x,y" in points from the window's top left,
///   clicked before saving (for example on a tile, to show the correction popover)
@MainActor
enum DevSnapshot {
    private static let environment = ProcessInfo.processInfo.environment

    static var isRequested: Bool { environment["SPELLDOWN_SNAPSHOT_OUT"] != nil }

    static func run(model: AppModel) {
        guard let image = environment["SPELLDOWN_SNAPSHOT_IMAGE"],
              let out = environment["SPELLDOWN_SNAPSHOT_OUT"] else { exit(2) }
        Task { @MainActor in
            await pause(1)
            // Keep the real pointer from raising hover help in the picture.
            NSApp.windows.forEach { $0.ignoresMouseEvents = true }
            NSApp.activate(ignoringOtherApps: true)
            model.open(URL(fileURLWithPath: image))
            // Wait for the suggestions, not only the tiles.
            for _ in 0..<100 where !(model.snapshot.showingStill && model.snapshot.advice != nil) { await pause(0.1) }
            await pause(1)
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "Spelldown Helper" })
            else { exit(3) }
            if let point = environment["SPELLDOWN_SNAPSHOT_CLICK"] {
                window.ignoresMouseEvents = false
                window.makeKeyAndOrderFront(nil)
                click(point, in: window)
                await pause(1.5)
            }
            guard save(window, to: URL(fileURLWithPath: out)) else { exit(4) }
            exit(0)
        }
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private static func click(_ text: String, in window: NSWindow) {
        let parts = text.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return }
        let location = NSPoint(x: parts[0], y: window.frame.height - parts[1])
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// The window and any popover over it. Only this app's own windows are captured,
    /// which needs no screen recording permission.
    private static func save(_ window: NSWindow, to url: URL) -> Bool {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        // Unavailable to Swift since the macOS 15 SDK, so look it up.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
        else { return false }
        let capture = unsafeBitCast(symbol, to: Capture.self)
        func picture(_ window: NSWindow) -> CGImage? {
            // Include only this window; ignore its shadow; full resolution.
            capture(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
        }

        guard let base = picture(window) else { return false }
        let scale = CGFloat(base.width) / window.frame.width
        guard let context = CGContext(
            data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        for other in NSApp.windows where other !== window && other.isVisible {
            guard other.frame.intersects(window.frame), let top = picture(other) else { continue }
            context.draw(top, in: CGRect(
                x: (other.frame.minX - window.frame.minX) * scale,
                y: (other.frame.minY - window.frame.minY) * scale,
                width: other.frame.width * scale, height: other.frame.height * scale))
        }
        guard let result = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
        else { return false }
        return (try? data.write(to: url)) != nil
    }
}
#endif
