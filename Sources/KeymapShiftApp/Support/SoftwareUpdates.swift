import AppKit
import Sparkle

@MainActor
final class SoftwareUpdates: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self
    )
    private var availableVersion: String?

    init?(bundle: Bundle = .main) {
        guard bundle.bundleIdentifier == AppConstants.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        super.init()
        _ = controller
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !state.userInitiated { availableVersion = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }

    func addMenuItems(to menu: NSMenu) {
        let title = availableVersion.map { "Update to " + $0 + "…" } ?? "Check for Updates…"
        let check = menu.addItem(withTitle: title, action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        check.target = controller
        check.isEnabled = controller.updater.canCheckForUpdates

        let checks = menu.addItem(withTitle: "Automatically Check for Updates", action: #selector(toggleChecks), keyEquivalent: "")
        checks.target = self
        checks.state = controller.updater.automaticallyChecksForUpdates ? .on : .off

        let install = menu.addItem(withTitle: "Automatically Install Updates", action: #selector(toggleDownloads), keyEquivalent: "")
        install.target = self
        install.isEnabled = controller.updater.automaticallyChecksForUpdates
        install.state = install.isEnabled && controller.updater.automaticallyDownloadsUpdates ? .on : .off
    }

    @objc private func toggleChecks() {
        controller.updater.automaticallyChecksForUpdates.toggle()
    }

    @objc private func toggleDownloads() {
        controller.updater.automaticallyDownloadsUpdates.toggle()
    }
}
