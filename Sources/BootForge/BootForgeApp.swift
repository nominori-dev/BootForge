import AppKit
import BootForgeSystem
import SwiftUI

@main
struct BootForgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(system: LiveSystem())

    var body: some Scene {
        Window("BootForge", id: "main") {
            ContentView(model: model)
                .onAppear { delegate.model = model }
        }
        .windowResizability(.contentSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)   // needed when launched as a bare executable (swift run)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting mid-write leaves a half-written drive, so ask first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isRunning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Stop writing and quit?"
        alert.informativeText = "The drive will be left incomplete and must be written again before it can be used."
        alert.addButton(withTitle: "Continue Writing")
        let quit = alert.addButton(withTitle: "Quit")
        quit.hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        model.cancel()
        return .terminateNow
    }
}
