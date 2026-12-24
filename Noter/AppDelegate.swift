import AppKit
import KeyboardShortcuts
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panelController: PanelController?
    private var menuBarController: MenuBarController?
    private var onboardingController: OnboardingWindowController?
    private var preferencesController: PreferencesWindowController?
    private var preferencesObserver: NSObjectProtocol?
    private(set) var app: AppViewModel?

    /// `NoterTests` is hosted by the real app (`TEST_HOST`), under the real
    /// bundle id and so inside the user's own sandbox container. Launching
    /// normally there opened their actual vault, ran the trash purge on it, and
    /// pointed their login item at whichever DerivedData build was under test.
    private static var isHostingTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_: Notification) {
        guard !Self.isHostingTests else { return }

        // Re-apply the launch-at-login intent before anything else. Installing a
        // new build replaces the app bundle, which can invalidate the existing
        // SMAppService registration — without this the feature would quietly
        // stop working after an update, with nothing in the UI looking wrong.
        LoginItem.reconcile()

        do {
            let viewModel = try AppViewModel()
            app = viewModel

            let controller = PanelController(contentFactory: {
                AnyView(RootContainerView(app: viewModel))
            })
            controller.onWillShow = { [weak controller] in
                // Re-read the vault every time the popup opens, so notes edited
                // in Obsidian (or arriving via sync) while Noter ran are picked
                // up instead of being overwritten by the next autosave. This
                // also purges trash older than 14 days, since reload() does.
                viewModel.refreshFromDisk()
                // "Show Noter" also works on a popup that is already up, and the
                // idle reset must not swap out a note that never left the screen.
                guard let controller, !controller.isVisible else { return }
                let minutes = UserDefaults.standard.object(forKey: SettingsKey.idleNewNoteMinutes) as? Int
                    ?? SettingsKey.defaultIdleNewNoteMinutes
                guard minutes > 0,
                      let lastHiddenAt = controller.lastHiddenAt,
                      Date().timeIntervalSince(lastHiddenAt) > Double(minutes) * 60
                else { return }
                viewModel.editor.startBlankDraft()
            }
            // A pinned popup can stay open for hours, so showing it isn't the
            // only moment the vault may have moved on.
            controller.onDidBecomeKey = { viewModel.refreshFromDisk() }
            panelController = controller
            preferencesController = PreferencesWindowController(app: viewModel)

            menuBarController = MenuBarController(
                onToggle: { [weak controller] in controller?.toggle() },
                onShow: { [weak controller] in controller?.show() },
                onShowPreferences: { [weak self] in self?.showPreferences() }
            )
            KeyboardShortcuts.onKeyDown(for: .toggleNoter) { [weak controller] in
                controller?.toggle()
            }

            preferencesObserver = NotificationCenter.default.addObserver(
                forName: .noterShowPreferences,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.showPreferences()
                }
            }

            if !UserDefaults.standard.bool(forKey: SettingsKey.didOnboard) {
                showOnboarding(app: viewModel, after: controller)
            }
        } catch {
            presentFatalError("Failed to initialize Noter: \(error.localizedDescription)")
        }
    }

    /// The editor holds the only copy of text that couldn't be saved, and the
    /// banner saying so may be in a popup that is already hidden.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard let editor = app?.editor, !editor.flush() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit without saving this note?"
        let reason = editor.saveError ?? "Not saved: the note could not be written"
        alert.informativeText = "\(reason). Quitting now loses your latest changes to it."
        alert.alertStyle = .critical
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() != .alertSecondButtonReturn else { return .terminateNow }
        panelController?.show()
        return .terminateCancel
    }

    func applicationWillTerminate(_: Notification) {
        app?.editor.flush()
        if let observer = preferencesObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func showPreferences() {
        preferencesController?.show()
    }

    private func showOnboarding(app: AppViewModel, after controller: PanelController) {
        let onboarding = OnboardingWindowController(app: app) { [weak self] in
            self?.onboardingController = nil
            controller.show()
        }
        onboardingController = onboarding
        onboarding.show()
    }

    private func presentFatalError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Noter could not start"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        NSApp.terminate(nil)
    }
}
