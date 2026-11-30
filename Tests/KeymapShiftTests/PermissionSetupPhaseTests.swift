import Testing
@testable import KeymapShiftApp

@Test(arguments: [AppModel.MonitoringState.stopped, .starting, .active, .failed])
func missingPermissionNeverShowsSetupReady(monitoring: AppModel.MonitoringState) {
    #expect(PermissionSetupPhase(permission: .unknown, monitoring: monitoring) == .needsAccess)
}

@Test
func setupRequiresConfirmedMonitoringAndDistinguishesFailure() {
    let permission = PermissionState(accessibility: .granted)
    #expect(PermissionSetupPhase(permission: permission, monitoring: .stopped) == .starting)
    #expect(PermissionSetupPhase(permission: permission, monitoring: .starting) == .starting)
    #expect(PermissionSetupPhase(permission: permission, monitoring: .failed) == .monitoringFailed)
    #expect(PermissionSetupPhase(permission: permission, monitoring: .active) == .ready)
}
