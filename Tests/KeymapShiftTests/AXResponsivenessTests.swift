import ApplicationServices
import Foundation
import Testing
@testable import KeymapShiftApp

@Test
func axTimeoutStopsAllRemainingInspectionRequests() {
    var time = 0.0
    let budget = AXQueryBudget(now: { time })
    var operations = 0
    let result = budget.perform(setTimeout: { timeout in
        #expect(timeout > 0 && timeout <= AXQueryBudget.messagingTimeout)
        return .success
    }) {
        operations += 1
        time += 0.02
        return .cannotComplete
    }
    #expect(result == .cannotComplete)
    #expect(!budget.isValid)
    _ = budget.perform(setTimeout: { _ in Issue.record("Retried a failed inspection"); return .success }) {
        operations += 1
        return .success
    }
    #expect(operations == 1)
}

@Test
func axDeadlineRejectsLateSuccessAndDoesNotStartAnotherRequest() {
    var time = 0.0
    let budget = AXQueryBudget(duration: 0.025, now: { time })
    #expect(budget.perform(setTimeout: { _ in .success }) {
        time = 0.02
        return .success
    } == .success)
    let lateResult = budget.perform(setTimeout: { timeout in
        #expect(abs(timeout - 0.005) < 0.0001)
        return .success
    }) {
        time = 0.03
        return .success
    }
    #expect(lateResult == .cannotComplete)
    _ = budget.perform(setTimeout: { _ in .success }) {
        Issue.record("Started a request after the shared deadline")
        return .success
    }
}

@Test
func optionalUnsupportedAxAttributesDoNotAbortInspection() {
    let budget = AXQueryBudget(now: { 0 })
    #expect(budget.perform(setTimeout: { _ in .success }, operation: { .attributeUnsupported }) == .attributeUnsupported)
    #expect(budget.perform(setTimeout: { _ in .success }, operation: { .noValue }) == .noValue)
    #expect(budget.isValid)
}

@Test
func failedTimeoutConfigurationRefusesBeforeReading() {
    let budget = AXQueryBudget(now: { 0 })
    #expect(budget.perform(setTimeout: { _ in .invalidUIElement }) {
        Issue.record("Read without a configured timeout")
        return .success
    } == .cannotComplete)
    #expect(!budget.isValid)
}

@Test
func axBackoffSkipsTheSlowAppWithoutBlockingAnotherApp() {
    var backoff = AXResolutionBackoff()
    backoff.recordFailure(10, now: 1)
    #expect(!backoff.allows(10, now: 1.49))
    #expect(backoff.allows(20, now: 1.1))
    backoff.recordFailure(20, now: 1.1)
    #expect(!backoff.allows(10, now: 1.49))
    #expect(!backoff.allows(20, now: 1.49))
    #expect(backoff.allows(10, now: 1.5))
}

private final class InspectionReader: AXAttributeReading {
    var time = 0.0
    var delay = 0.0
    var role = kAXTextAreaRole
    var subrole: String?
    var failureAttribute: String?
    var requestedAttributes: [String] = []
    var timeouts: [Float] = []

    func setTimeout(_ element: AXUIElement, _ timeout: Float) -> AXError {
        timeouts.append(timeout)
        return .success
    }

    func copyAttribute(_ element: AXUIElement, _ name: String) -> (AXError, CFTypeRef?) {
        requestedAttributes.append(name)
        time += delay
        if name == failureAttribute { return (.cannotComplete, nil) }
        switch name {
        case kAXRoleAttribute: return (.success, role as CFString)
        case kAXSubroleAttribute:
            return subrole.map { (.success, $0 as CFString) } ?? (.attributeUnsupported, nil)
        case kAXValueAttribute: return (.success, "" as CFString)
        case kAXSelectedTextRangeAttribute:
            var range = CFRange(location: 0, length: 0)
            return (.success, AXValueCreate(.cfRange, &range))
        case kAXChildrenAttribute: return (.success, [element] as CFArray)
        default: return (.attributeUnsupported, nil)
        }
    }

    func isAttributeSettable(_ element: AXUIElement, _ name: String) -> (AXError, Bool) {
        requestedAttributes.append(name)
        time += delay
        return (.success, true)
    }

    func inspect(includeTree: Bool = false, bundleID: String = "com.example.Editor") -> AXFocusedElementSnapshot? {
        let budget = AXQueryBudget(now: { self.time })
        let element = SystemAXElement(axElement: AXUIElementCreateApplication(getpid()),
                                     queryBudget: budget, reader: self)
        return AXFocusedElementResolver().inspect(focusedElement: element,
            bundleID: bundleID, appName: "Editor", isSecureInput: false, includeTreeDiagnostic: includeTree)
    }
}

@Test
func emptyFocusedFieldIsInspectedWithoutWalkingItsChildren() throws {
    let reader = InspectionReader()
    let snapshot = try #require(reader.inspect())
    #expect(snapshot.context.supportsWritableAXText)
    #expect(snapshot.context.supportsSelectionRange)
    #expect(!reader.requestedAttributes.contains(kAXChildrenAttribute))
    #expect(!reader.requestedAttributes.contains(kAXFocusedUIElementAttribute))
    #expect(reader.requestedAttributes.filter { $0 == kAXRoleAttribute }.count == 1)
    #expect(reader.requestedAttributes.filter { $0 == kAXSelectedTextRangeAttribute }.count == 2) // Read and settable check.
    #expect(reader.requestedAttributes.count <= 8)
    #expect(reader.timeouts.allSatisfy { $0 > 0 && $0 <= AXQueryBudget.messagingTimeout })
}

@Test
func incompleteAxSafetyMetadataDiscardsTheEntireSnapshot() {
    let reader = InspectionReader()
    reader.failureAttribute = kAXSubroleAttribute
    #expect(reader.inspect() == nil)
    #expect(reader.requestedAttributes.last == kAXSubroleAttribute)
}

@Test
func diagnosticsShareTheInspectionDeadline() {
    let reader = InspectionReader()
    reader.delay = 0.003
    #expect(reader.inspect(includeTree: true) == nil)
    #expect(reader.requestedAttributes.count <= 14)
    #expect(reader.time < 0.044)
}

@Test
func focusedInspectionPreservesSecureAndTerminalClassification() throws {
    let reader = InspectionReader()
    reader.role = kAXTextFieldRole
    reader.subrole = kAXSecureTextFieldSubrole
    let secure = try #require(reader.inspect())
    #expect(secure.context.isPasswordLike)
    #expect(secure.context.controlKind == .secureTextField)
    reader.role = kAXTextAreaRole
    reader.subrole = nil
    let terminal = try #require(reader.inspect(bundleID: "com.apple.Terminal"))
    #expect(terminal.context.isTerminalLike)
    #expect(terminal.context.controlKind == .terminal)
}
