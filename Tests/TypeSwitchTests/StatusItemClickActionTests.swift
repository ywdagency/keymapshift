import AppKit
import Testing
@testable import TypeSwitchApp

@Test
func statusItemDistinguishesLeftAndRightClicks() {
    #expect(StatusItemClickAction.resolve(eventType: .leftMouseUp) == .showMenu)
    #expect(StatusItemClickAction.resolve(eventType: .rightMouseUp) == .toggleAutoFix)
    #expect(StatusItemClickAction.resolve(eventType: .mouseMoved) == .ignore)
}

@Test @MainActor
func menuStatusDistinguishesUserPreferenceFromWorkingMonitoring() {
    let model = AppModel()
    model.autoFixEnabled = true
    model.permissionState = PermissionState(inputMonitoring: .missing, accessibility: .granted)
    #expect(model.switcherStatusTitle == "Switcher: Permissions Required")
    #expect(model.switcherToolTip.contains("Input Monitoring"))
    model.permissionState.inputMonitoring = .granted
    model.monitoringState = .failed
    #expect(model.switcherStatusTitle == "Switcher: Monitoring Unavailable")
    model.monitoringState = .active
    #expect(model.switcherStatusTitle == "Switcher: ON")
    #expect(!model.switcherNeedsAttention)
    model.autoFixEnabled = false
    #expect(model.switcherStatusTitle == "Switcher: OFF")
    #expect(!model.switcherNeedsAttention)
}
