import SwiftUI

@main
struct WinBootApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("WinBoot", id: "wizard") {
            WizardView(wizard: delegate.wizard)
                .windowDismissBehavior(delegate.wizard.screen == .writing ? .disabled : .enabled)
                .windowResizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { delegate.wizard.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(delegate.wizard.screen != .setup || delegate.wizard.showHelp || delegate.wizard.showSettings)
            }
            CommandGroup(replacing: .help) {
                Button("WinBoot Help") { delegate.wizard.showHelp = true }
                    .keyboardShortcut("?", modifiers: .command)
                    .disabled(delegate.wizard.showSettings)
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let wizard = Wizard()

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if wizard.screen == .writing {
            let alert = NSAlert()
            alert.messageText = "Wait for your USB drive to finish"
            alert.informativeText = "Keep the drive connected while WinBoot creates and verifies the installer."
            alert.runModal()
            return .terminateCancel
        }
        guard wizard.hasWork else { return .terminateNow }
        Task {
            await wizard.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
