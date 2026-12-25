import AppKit
import BootForgeSystem
import SwiftUI

@main
struct BootForgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(system: LiveSystem())
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("BootForge", id: "main") {
            ContentView(model: model)
                .onAppear {
                    delegate.model = model
                    delegate.showWindow = { openWindow(id: "main") }
                }
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appInfo) {
                Button("About BootForge") { showAboutPanel() }
            }
        }
    }
}

/// The standard About panel, with the author and a link to the source code.
@MainActor private func showAboutPanel() {
    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    let style: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
        .foregroundColor: NSColor.labelColor,
        .paragraphStyle: centered,
    ]
    let credits = NSMutableAttributedString(string: "Made by nominori-dev\n", attributes: style)
    credits.append(NSAttributedString(
        string: "github.com/nominori-dev/BootForge",
        attributes: style.merging([.link: URL(string: "https://github.com/nominori-dev/BootForge")!]) { $1 }))
    NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    var showWindow: () -> Void = {}

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)   // needed when launched as a bare executable (swift run)
        NSApp.activate()
        // Fixed-size utility window: no full screen, zoom button disabled (HIG: disable, don't hide).
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            // Deferred: SwiftUI re-applies its own window configuration right after the window appears.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    window.collectionBehavior.insert(.fullScreenNone)
                    window.standardWindowButton(.zoomButton)?.isEnabled = false
                }
            }
        }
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
        guard alert.runModal() == .alertSecondButtonReturn else {
            showWindow()   // closing the window also leads here; bring back the progress and Stop button
            return .terminateCancel
        }
        // Quit only after diskutil / wimlib have stopped and the image is detached.
        Task {
            await model.cancelAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
