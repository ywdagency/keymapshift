import AppKit
import SwiftUI

@MainActor
final class SettingsWindowPresenter: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowPresenter()

    private var window: NSWindow?

    func show(appModel: AppModel, coordinator: LayoutCoordinator) {
        NSApp.setActivationPolicy(.regular)
        let window = self.window ?? makeWindow(appModel: appModel, coordinator: coordinator)
        self.window = window
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        if Bundle.main.bundleURL.pathExtension == "app" {
            // A status-item action can run while the previous app still owns activation.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        } else {
            NSApp.activate()
        }
    }

    private func makeWindow(appModel: AppModel, coordinator: LayoutCoordinator) -> NSWindow {
        let hostingController = NSHostingController(
            rootView: SettingsView(appModel: appModel, coordinator: coordinator)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = "\(AppConstants.applicationName) Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        if !NSApp.windows.contains(where: { $0 !== window && $0.isVisible && $0.canBecomeKey }) {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
