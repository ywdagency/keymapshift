import AppKit
import Testing
@testable import KeymapShiftApp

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
    model.permissionState = PermissionState(accessibility: .missing)
    #expect(model.switcherStatusTitle == "Switcher: Permissions Required")
    #expect(model.switcherToolTip.contains("Accessibility"))
    model.permissionState.accessibility = .granted
    model.monitoringState = .failed
    #expect(model.switcherStatusTitle == "Switcher: Monitoring Unavailable")
    model.monitoringState = .active
    #expect(model.switcherStatusTitle == "Switcher: ON")
    #expect(!model.switcherNeedsAttention)
    model.autoFixEnabled = false
    #expect(model.switcherStatusTitle == "Switcher: OFF")
    #expect(!model.switcherNeedsAttention)
}
