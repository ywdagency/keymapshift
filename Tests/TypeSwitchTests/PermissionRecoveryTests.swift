import Foundation
import Testing
@testable import TypeSwitchApp

private final class RecoveryPermissionsClient: PermissionsClient {
    var input = false
    var accessibility = false
    var prompts = 0
    func preflightInputMonitoring() -> Bool { input }
    func requestInputMonitoring() -> Bool { prompts += 1; return input }
    func isAccessibilityTrusted(prompt: Bool) -> Bool {
        if prompt { prompts += 1 }
        return accessibility
    }
}

private final class RecoveryInputMonitor: InputMonitoring, @unchecked Sendable {
    var starts = 0
    var stops = 0
    var handlers: [@Sendable (InputMonitorStatus) -> Void] = []
    @MainActor func start(eventHandler: @escaping @Sendable (MonitoredInputEvent) -> Void,
                          statusHandler: @escaping @Sendable (InputMonitorStatus) -> Void) {
        starts += 1
        handlers.append(statusHandler)
    }
    @MainActor func refreshKeyboardLayout() {}
    func stop() { stops += 1 }
    func latestEventSequence() -> UInt64 { 0 }
    func beginRewrite(expectedSequence: UInt64, isContextCurrent: @escaping @Sendable () -> Bool) -> Bool { false }
    func finishRewrite() {}
    func canContinueRewrite() -> Bool { false }
    func armCorrectionUndo(expiresAt: Date, expectedSequence: UInt64,
                           contextIsCurrent: @escaping @Sendable () -> Bool) -> Bool { false }
    func invalidateCorrectionUndo() {}
}

private struct RecoveryDiagnosticWriter: DiagnosticFileWriting {
    func append(event: DiagnosticEvent, context: AppContext) {}
    func appendFocusDiagnostic(summary: String) {}
    func appendTrace(summary: String) {}
}

@MainActor
private final class RecoveryFixture {
    let defaults = IsolatedUserDefaults()
    let client = RecoveryPermissionsClient()
    let monitor = RecoveryInputMonitor()
    let model = AppModel()
    let retryInterval: TimeInterval
    init(retryInterval: TimeInterval = 0) { self.retryInterval = retryInterval }
    lazy var coordinator = LayoutCoordinator(
        appModel: model,
        permissionsController: PermissionsController(client: client),
        inputMonitor: monitor,
        monitorRetryInterval: retryInterval,
        diagnosticsLogger: DiagnosticsLogger(fileWriter: RecoveryDiagnosticWriter()),
        appSettingsStore: AppSettingsStore(defaults: defaults.defaults),
        appPolicyStore: AppPolicyStore(defaults: defaults.defaults),
        appLayoutRuleStore: AppLayoutRuleStore(defaults: defaults.defaults)
    )

    func grantPermissions() { client.input = true; client.accessibility = true }

    func emit(_ status: InputMonitorStatus, handler: Int = 0) async {
        monitor.handlers[handler](status)
        // The production callback crosses from the tap thread to MainActor.
        // A MainActor barrier waits for that already-enqueued status task.
        await Task { @MainActor in }.value
    }
}

@Test @MainActor
func recoveryStartsOnlyAfterBothPermissionsAndConfirmedTap() async {
    let fixture = RecoveryFixture()
    await fixture.coordinator.activate()
    #expect(fixture.monitor.starts == 0)
    #expect(fixture.model.switcherNeedsAttention)
    fixture.client.input = true
    fixture.coordinator.refreshPermissions()
    #expect(fixture.monitor.starts == 0)
    fixture.client.accessibility = true
    fixture.coordinator.refreshPermissions()
    #expect(fixture.monitor.starts == 1)
    #expect(fixture.model.monitoringState == .starting)
    #expect(fixture.model.operatingMode != .monitoring)
    #expect(fixture.model.switcherStatusTitle != "Switcher: ON")
    fixture.coordinator.refreshPermissions()
    #expect(fixture.monitor.starts == 1)
    await fixture.emit(.eventTapCreated)
    #expect(fixture.model.operatingMode == .monitoring)
    #expect(fixture.model.switcherStatusTitle == "Switcher: ON")
    #expect(fixture.client.prompts == 0)
}

@Test(arguments: RequiredPermission.allCases) @MainActor
func revokedPermissionsStopMonitoringAndOldCallbacksCannotRestoreIt(permission: RequiredPermission) async {
    let fixture = RecoveryFixture()
    fixture.grantPermissions()
    await fixture.coordinator.activate()
    await fixture.emit(.eventTapCreated)
    switch permission {
    case .accessibility: fixture.client.accessibility = false
    case .inputMonitoring: fixture.client.input = false
    }
    fixture.coordinator.refreshPermissions()
    #expect(fixture.monitor.stops == 1)
    #expect(fixture.model.operatingMode == .permissionsRequired)
    #expect(fixture.model.monitoringState == .stopped)
    await fixture.emit(.eventTapCreated)
    #expect(fixture.model.operatingMode == .permissionsRequired)
    fixture.grantPermissions()
    fixture.coordinator.refreshPermissions()
    #expect(fixture.monitor.starts == 2)
    await fixture.emit(.eventTapCreationFailed)
    #expect(fixture.model.monitoringState == .starting)
    await fixture.emit(.eventTapCreated, handler: 1)
    #expect(fixture.model.monitoringState == .active)
    #expect(fixture.client.prompts == 0)
}

@Test @MainActor
func repeatedPermissionChecksDoNotTightLoopFailedTapCreation() async {
    let fixture = RecoveryFixture(retryInterval: 60)
    fixture.grantPermissions()
    await fixture.coordinator.activate()
    await fixture.emit(.eventTapCreationFailed)
    for _ in 0..<10 { fixture.coordinator.refreshPermissions() }
    #expect(fixture.monitor.starts == 1)
    #expect(fixture.model.monitoringState == .failed)
    #expect(fixture.model.statusMessage.contains("could not start"))
    #expect(fixture.client.prompts == 0)
}

@Test @MainActor
func failedTapCanRetryAndIsNeverReportedAsRunning() async {
    let fixture = RecoveryFixture()
    fixture.grantPermissions()
    await fixture.coordinator.activate()
    await fixture.emit(.eventTapCreationFailed)
    #expect(fixture.monitor.stops == 1)
    #expect(fixture.model.operatingMode == .blocked)
    #expect(fixture.model.monitoringState == .failed)
    #expect(fixture.model.switcherNeedsAttention)
    #expect(fixture.model.statusMessage.contains("could not start"))
    fixture.coordinator.refreshPermissions()
    #expect(fixture.monitor.starts == 2)
    await fixture.emit(.eventTapCreated, handler: 1)
    #expect(fixture.model.monitoringState == .active)
    #expect(fixture.client.prompts == 0)
}

@Test @MainActor
func backgroundPermissionPollingFindsGrantsWithoutActivatingApp() async throws {
    let fixture = RecoveryFixture()
    await fixture.coordinator.activate()
    fixture.grantPermissions()
    // No activation notification or explicit refresh: this exercises the timer.
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while fixture.monitor.starts == 0 && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(fixture.monitor.starts == 1)
    #expect(fixture.client.prompts == 0)
}
