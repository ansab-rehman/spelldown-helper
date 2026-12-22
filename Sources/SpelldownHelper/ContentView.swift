import AppKit
import SpelldownCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            cameraSide
                .frame(minWidth: 340, maxWidth: .infinity)
            Divider()
            boards
                .padding(12)
                .frame(width: 750)
        }
        .toolbar {
            ToolbarItemGroup {
                Picker("Camera", selection: Binding(get: { model.cameraID },
                                                    set: { model.userPicked(camera: $0) })) {
                    if model.cameras.isEmpty { Text("No camera").tag("") }
                    ForEach(model.cameras) { Text($0.name).tag($0.id) }
                }
                .help("Camera")

                Picker("Flip", selection: $model.mirror) {
                    Text("Auto").tag(MirrorMode.auto)
                    Text("Normal").tag(MirrorMode.normal)
                    Text("Flipped").tag(MirrorMode.flipped)
                }
                .pickerStyle(.segmented)
                .help("Whether the camera picture is mirrored")

                Button("Open image…") { model.openImage() }
                    .keyboardShortcut("o")
                Button("New game") { model.newGame() }
                    .keyboardShortcut("n")
            }
        }
    }

    private var cameraSide: some View {
        VStack(spacing: 0) {
            ZStack {
                PreviewView(view: model.preview)
                if model.permissionDenied && !model.snapshot.showingStill {
                    permissionMessage
                } else if !model.cameraOn && !model.snapshot.showingStill {
                    cameraOffMessage
                }
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(statusColor).frame(width: 10, height: 10)
                    Text(model.errorMessage ?? statusText)
                        .font(.title3)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Button { model.toggleCamera() } label: {
                        Label(model.cameraOn ? "Stop camera" : "Start camera",
                              systemImage: model.cameraOn ? "video.slash.fill" : "video.fill")
                    }
                    .disabled(!model.canToggleCamera)
                    Spacer()
                    if model.snapshot.showingStill {
                        Button(model.cameraOn ? "Back to camera" : "Close image") { model.backToCamera() }
                    }
                }
                .controlSize(.large)
            }
            .padding(10)
        }
    }

    private var cameraOffMessage: some View {
        VStack(spacing: 12) {
            Image(systemName: "video.slash").font(.system(size: 40))
            Text("Camera is off").font(.title2.bold())
        }
        .foregroundStyle(.white)
    }

    private var permissionMessage: some View {
        VStack(spacing: 12) {
            Image(systemName: "video.slash").font(.system(size: 40))
            Text("Camera access is off").font(.title2.bold())
            Text("Allow Spelldown Helper in System Settings → Privacy & Security → Camera, then reopen the app. Open image… works without it.")
                .multilineTextAlignment(.center)
            Button("Open Camera Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding()
    }

    private var statusText: String {
        let flipped = model.snapshot.mirrored ? " (flipped picture)" : ""
        switch model.snapshot.tracking {
        case .waiting: return model.cameraOn ? "Show the four boxes to the camera" : "Camera is off"
        case .reading: return "Reading" + flipped
        case .lost: return "Board out of view, keeping the last result"
        case .still: return "Showing opened image" + flipped
        case .noBoardInImage: return "No board found in that image"
        }
    }

    private var statusColor: Color {
        if model.errorMessage != nil { return .red }
        switch model.snapshot.tracking {
        case .reading, .still: return .green
        case .lost, .noBoardInImage: return .orange
        case .waiting: return .secondary
        }
    }

    private var boards: some View {
        let names = ["Top left", "Top right", "Bottom left", "Bottom right"]
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<2, id: \.self) { line in
                GridRow {
                    ForEach(0..<2, id: \.self) { side in
                        let box = line * 2 + side
                        BoardPanel(
                            title: names[box],
                            board: model.snapshot.boards[box],
                            advice: model.snapshot.advice?.boards[box],
                            isBest: model.snapshot.advice?.bestBox == box,
                            correct: { model.correct(box: box, row: $0, column: $1, tile: $2) })
                    }
                }
            }
        }
    }
}
