import Testing
@testable import KeymapShiftApp

private final class FakePermissionsClient: PermissionsClient {
    var trusted = false
    var prompted = false
    var requests = 0
    func isAccessibilityTrusted(prompt: Bool) -> Bool {
        if prompt { requests += 1; return prompted }
        return trusted
    }
}

@MainActor @Test
func accessibilityAloneIsTheRequiredPermission() {
    #expect(RequiredPermission.allCases == [.accessibility])
    let client = FakePermissionsClient()
    let controller = PermissionsController(client: client)
    #expect(controller.refreshState().missingPermissionNames == ["Accessibility"])
    #expect(controller.refreshState().missingSummary == "Missing: Accessibility")
    #expect(client.requests == 0)
    client.trusted = true
    #expect(controller.refreshState().isReadyForManualCorrection)
    #expect(client.requests == 0)
}

@MainActor @Test
func explicitAccessibilityRequestPromptsOnce() {
    let client = FakePermissionsClient()
    client.prompted = true
    #expect(PermissionsController(client: client).request(.accessibility).accessibility == .granted)
    #expect(client.requests == 1)
}

@MainActor @Test
func deniedRequestRemainsUnavailableUntilSystemConfirmsGrant() {
    let client = FakePermissionsClient()
    let controller = PermissionsController(client: client)
    #expect(controller.request(.accessibility).accessibility == .needsUserAction)
    #expect(!controller.refreshState().isReadyForManualCorrection)
    client.trusted = true
    #expect(controller.refreshState().isReadyForManualCorrection)
    #expect(client.requests == 1)
}

@MainActor @Test
func alreadyGrantedPermissionsDoNotPromptAgainAndRevocationIsDetected() {
    let client = FakePermissionsClient()
    client.trusted = true
    let controller = PermissionsController(client: client)
    #expect(controller.request(.accessibility).isReadyForManualCorrection)
    #expect(client.requests == 0)
    client.trusted = false
    #expect(!controller.refreshState().isReadyForManualCorrection)
    #expect(controller.request(.accessibility).accessibility == .needsUserAction)
    #expect(client.requests == 1)
}
