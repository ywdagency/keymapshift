import AppKit
import SwiftUI

@MainActor
final class PermissionSetupWindowPresenter: NSObject, NSWindowDelegate {
    static let shared = PermissionSetupWindowPresenter()
    private var window: NSWindow?

    func show(appModel: AppModel, coordinator: LayoutCoordinator) {
        NSApp.setActivationPolicy(.regular)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let view = PermissionSetupView(
            appModel: appModel,
            requestAccess: { coordinator.requestPermission(.accessibility) },
            refresh: { coordinator.refreshPermissions() },
            finish: { [weak self] in self?.window?.close() }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Set Up \(AppConstants.applicationName)"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        if !NSApp.windows.contains(where: { $0 !== window && $0.isVisible && $0.canBecomeKey }) {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
