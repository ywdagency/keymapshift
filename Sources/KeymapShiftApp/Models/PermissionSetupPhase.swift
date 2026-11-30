import Foundation

/// Permission alone does not prove the event tap is running.
enum PermissionSetupPhase: Equatable {
    case needsAccess, starting, ready, monitoringFailed

    init(permission: PermissionState, monitoring: AppModel.MonitoringState) {
        guard permission.isReadyForManualCorrection else { self = .needsAccess; return }
        switch monitoring {
        case .active: self = .ready
        case .failed: self = .monitoringFailed
        case .stopped, .starting: self = .starting
        }
    }
}
