@preconcurrency import ApplicationServices
import Foundation

protocol PermissionsClient {
    func isAccessibilityTrusted(prompt: Bool) -> Bool
}

struct SystemPermissionsClient: PermissionsClient {
    func isAccessibilityTrusted(prompt: Bool) -> Bool {
        if prompt {
            return AXIsProcessTrustedWithOptions([
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary)
        }

        return AXIsProcessTrusted()
    }
}

@MainActor
final class PermissionsController {
    private let client: PermissionsClient

    init(client: PermissionsClient = SystemPermissionsClient()) {
        self.client = client
    }

    func refreshState() -> PermissionState {
        PermissionState(
            accessibility: client.isAccessibilityTrusted(prompt: false) ? .granted : .missing
        )
    }

    func request(_ permission: RequiredPermission) -> PermissionState {
        var state = refreshState()
        guard state.status(for: permission) != .granted else {
            return state
        }
        switch permission {
        case .accessibility:
            state.accessibility = client.isAccessibilityTrusted(prompt: true) ? .granted : .needsUserAction
        }
        return state
    }
}
