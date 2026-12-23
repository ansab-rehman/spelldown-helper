import SwiftUI

@main
struct SpelldownHelperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Spelldown Helper", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 1100, minHeight: 700)
                .onAppear { model.start() }
        }
        .defaultSize(width: 1320, height: 780)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Forget learned words…") { model.forgetLearnedWords() }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when run unbundled (swift run).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
