import AppKit
import ApplicationServices
import Carbon
import Foundation

struct AXFocusedElementSnapshot {
    let context: AppContext
    let element: AXElementProtocol
    let diagnostic: AXFocusedElementDiagnostic
}

struct AXFocusedElementDiagnostic: Equatable {
    let summary: String
}

protocol FocusedElementResolving {
    func resolveFocusedElement(includeTreeDiagnostic: Bool) -> AXFocusedElementSnapshot?
}

extension FocusedElementResolving {
    func resolveFocusedElement() -> AXFocusedElementSnapshot? {
        resolveFocusedElement(includeTreeDiagnostic: false)
    }
}

final class AXFocusedElementResolver: FocusedElementResolving {
    private var backoff = AXResolutionBackoff()

    func resolveFocusedElement(includeTreeDiagnostic: Bool) -> AXFocusedElementSnapshot? {
        guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontmostApp.bundleIdentifier,
              backoff.allows(frontmostApp.processIdentifier, now: ProcessInfo.processInfo.systemUptime)
        else {
            return nil
        }

        let budget = AXQueryBudget()
        defer {
            if !budget.isValid {
                backoff.recordFailure(frontmostApp.processIdentifier, now: ProcessInfo.processInfo.systemUptime)
            }
        }
        guard let focusedObject = focusedElementObject(for: frontmostApp, budget: budget) else {
            return nil
        }

        let focusedElement = SystemAXElement(axElement: focusedObject, queryBudget: budget)
        guard let snapshot = inspect(
            focusedElement: focusedElement,
            bundleID: bundleID,
            appName: frontmostApp.localizedName ?? bundleID,
            isSecureInput: IsSecureEventInputEnabled(),
            includeTreeDiagnostic: includeTreeDiagnostic
        ), budget.isValid,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmostApp.processIdentifier
        else { return nil }

        // Inspection deadlines must not expire a later, independently validated rewrite.
        return AXFocusedElementSnapshot(context: snapshot.context,
            element: SystemAXElement(axElement: focusedObject), diagnostic: snapshot.diagnostic)
    }

    func inspect(
        focusedElement: SystemAXElement,
        bundleID: String,
        appName: String,
        isSecureInput: Bool,
        includeTreeDiagnostic: Bool = false
    ) -> AXFocusedElementSnapshot? {
        // Inspect only the actual focus. Searching its descendants can select an unrelated
        // field and turns a single keystroke into hundreds of synchronous AX messages.
        guard let role = focusedElement.role else { return nil }
        let subrole = focusedElement.subrole
        let passwordLike = [role, subrole].compactMap { $0?.lowercased() }
            .contains { $0.contains("secure") || $0.contains("password") }
        let valueSettable = focusedElement.isValueSettable
        let selectedTextSettable = focusedElement.isSelectedTextSettable
        let hasSelection = (try? focusedElement.selectedTextRange()) != nil
        let context = AppContext(
            frontmostBundleID: bundleID,
            frontmostAppName: appName,
            controlKind: classifyControlKind(bundleID: bundleID, role: role, passwordLike: passwordLike),
            isSecureInput: isSecureInput,
            isPasswordLike: passwordLike,
            isTerminalLike: isTerminalBundleID(bundleID),
            supportsWritableAXText: valueSettable || selectedTextSettable,
            supportsSelectionRange: hasSelection
        )
        let diagnostic = focusedElement.diagnostic(
            appName: appName,
            bundleID: bundleID,
            includeTree: includeTreeDiagnostic,
            focusedSummary: "focused[depth=0] role=\(role) subrole=\(subrole ?? "nil") settable=\(valueSettable) selectedTextSettable=\(selectedTextSettable) selectedTextRangeSettable=\(focusedElement.isSelectedTextRangeSettable) valueLength=\(focusedElement.stringValueLength) selection=\(hasSelection)"
        )
        guard focusedElement.inspectionIsValid else { return nil }
        return AXFocusedElementSnapshot(context: context, element: focusedElement, diagnostic: diagnostic)
    }

    private func focusedElementObject(for frontmostApp: NSRunningApplication, budget: AXQueryBudget) -> AXUIElement? {
        // Messages' system-wide focus can still point at the previous field while a
        // word is being committed. Use the same application focus as the rewrite guard.
        if frontmostApp.bundleIdentifier == MessagesComposerRewrite.bundleID {
            let app = AXUIElementCreateApplication(frontmostApp.processIdentifier)
            return axElementAttribute(app, kAXFocusedUIElementAttribute, budget: budget)
        }
        let systemWide = AXUIElementCreateSystemWide()
        if let focusedObject = axElementAttribute(systemWide, kAXFocusedUIElementAttribute, budget: budget) {
            return focusedObject
        }

        let appElement = AXUIElementCreateApplication(frontmostApp.processIdentifier)
        if let focusedObject = axElementAttribute(appElement, kAXFocusedUIElementAttribute, budget: budget) {
            return focusedObject
        }

        return axElementAttribute(appElement, kAXFocusedWindowAttribute, budget: budget)
    }

    private func axElementAttribute(_ element: AXUIElement, _ attribute: String, budget: AXQueryBudget) -> AXUIElement? {
        var object: CFTypeRef?
        let result = budget.perform(setTimeout: { AXUIElementSetMessagingTimeout(element, $0) }) {
            AXUIElementCopyAttributeValue(element, attribute as CFString, &object)
        }
        guard result == .success, let object, CFGetTypeID(object) == AXUIElementGetTypeID() else {
            return nil
        }
        return (object as! AXUIElement)
    }

    private func classifyControlKind(bundleID: String, role: String, passwordLike: Bool) -> AppContext.ControlKind {
        if isTerminalBundleID(bundleID) {
            return .terminal
        }

        if passwordLike {
            return .secureTextField
        }

        if bundleID == "com.apple.Safari" || bundleID == "com.google.Chrome" {
            if role == kAXTextFieldRole as String {
                return .browserTextInput
            }
            if role == kAXTextAreaRole as String {
                return .browserTextArea
            }
            return .browserContentEditable
        }

        if role == kAXTextFieldRole as String || role == kAXTextAreaRole as String || role == kAXComboBoxRole as String {
            return .nativeTextInput
        }

        return .unknown
    }

    private func isTerminalBundleID(_ bundleID: String) -> Bool {
        Set(["com.apple.Terminal", "com.googlecode.iterm2"]).contains(bundleID)
    }
}

final class SystemAXElement: AXElementProtocol {
    let axElement: AXUIElement
    private let queryBudget: AXQueryBudget?
    private let reader: AXAttributeReading

    init(axElement: AXUIElement, queryBudget: AXQueryBudget? = nil,
         reader: AXAttributeReading = SystemAXAttributeReader()) {
        self.axElement = axElement
        self.queryBudget = queryBudget
        self.reader = reader
        _ = reader.setTimeout(axElement, AXQueryBudget.messagingTimeout)
    }

    var inspectionIsValid: Bool { queryBudget?.isValid ?? true }

    private func query(_ operation: () -> AXError) -> AXError {
        guard let queryBudget else { return operation() }
        return queryBudget.perform(setTimeout: { reader.setTimeout(axElement, $0) }, operation: operation)
    }

    private func copyAttribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = query {
            let response = reader.copyAttribute(axElement, name)
            value = response.1
            return response.0
        }
        return result == .success ? value : nil
    }

    var identifier: String? { stringAttribute(named: kAXIdentifierAttribute) }

    var role: String? {
        stringAttribute(named: kAXRoleAttribute)
    }

    var subrole: String? {
        stringAttribute(named: kAXSubroleAttribute)
    }

    var isValueSettable: Bool {
        isAttributeSettable(kAXValueAttribute as CFString)
    }

    var isSelectedTextSettable: Bool {
        isAttributeSettable(kAXSelectedTextAttribute as CFString)
    }

    var isSelectedTextRangeSettable: Bool {
        isAttributeSettable(kAXSelectedTextRangeAttribute as CFString)
    }

    private func isAttributeSettable(_ attribute: CFString) -> Bool {
        var settable = DarwinBoolean(false)
        let result = query {
            let response = reader.isAttributeSettable(axElement, attribute as String)
            settable = DarwinBoolean(response.1)
            return response.0
        }
        return result == .success && settable.boolValue
    }

    var children: [SystemAXElement] {
        let childAttributeNames = [
            kAXFocusedUIElementAttribute,
            kAXChildrenAttribute,
            kAXVisibleChildrenAttribute,
            kAXContentsAttribute,
            kAXSelectedChildrenAttribute,
            "AXChildrenInNavigationOrder",
            "AXTabs",
            "AXRows",
            "AXColumns",
            "AXVisibleCells",
            "AXLinkedUIElements"
        ]
        var seenHashes = Set<CFHashCode>()
        return childAttributeNames.flatMap { childElements(from: $0 as String) }
            .filter { child in
                let hash = CFHash(child.axElement)
                guard seenHashes.contains(hash) == false else {
                    return false
                }
                seenHashes.insert(hash)
                return true
            }
    }

    private func childElements(from attributeName: String) -> [SystemAXElement] {
        guard let value = copyAttribute(attributeName) else {
            return []
        }

        if CFGetTypeID(value) == AXUIElementGetTypeID() {
            return [SystemAXElement(axElement: value as! AXUIElement, queryBudget: queryBudget, reader: reader)]
        }

        guard let rawChildren = value as? [AXUIElement] else {
            return []
        }

        return rawChildren.map { SystemAXElement(axElement: $0, queryBudget: queryBudget, reader: reader) }
    }

    func stringValue() throws -> String? {
        stringAttribute(named: kAXValueAttribute)
    }

    func selectedText() throws -> String? {
        stringAttribute(named: kAXSelectedTextAttribute)
    }

    func selectedTextRange() throws -> CFRange? {
        guard let value = copyAttribute(kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }

        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cfRange else {
            return nil
        }

        var range = CFRange()
        AXValueGetValue(axValue, .cfRange, &range)
        return range
    }

    func setStringValue(_ value: String) throws {
        guard isValueSettable else {
            throw AXElementError.notWritable
        }

        let result = AXUIElementSetAttributeValue(axElement, kAXValueAttribute as CFString, value as CFTypeRef)
        guard result == .success else {
            throw AXElementError.notWritable
        }
    }

    func setSelectedText(_ value: String) throws {
        guard isSelectedTextSettable else {
            throw AXElementError.unsupported
        }

        let result = AXUIElementSetAttributeValue(
            axElement,
            kAXSelectedTextAttribute as CFString,
            value as CFTypeRef
        )
        guard result == .success else {
            throw AXElementError.unsupported
        }
    }

    func setSelectedTextRange(_ range: CFRange) throws {
        var mutableRange = range
        guard let axValue = AXValueCreate(.cfRange, &mutableRange) else {
            throw AXElementError.invalidRange
        }

        let result = AXUIElementSetAttributeValue(axElement, kAXSelectedTextRangeAttribute as CFString, axValue)
        guard result == .success else {
            throw AXElementError.invalidRange
        }
    }

    private func stringAttribute(named name: String) -> String? {
        copyAttribute(name) as? String
    }

    fileprivate func diagnostic(
        appName: String,
        bundleID: String,
        includeTree: Bool,
        focusedSummary: String
    ) -> AXFocusedElementDiagnostic {
        let treeSummary = includeTree
            ? " | tree=\(redactedTreeSummary(maxDepth: 3, maxVisited: 24))"
            : ""
        return AXFocusedElementDiagnostic(
            summary: "\(appName) (\(bundleID)) | \(focusedSummary)\(treeSummary)"
        )
    }

    private func redactedAXSummary(prefix: String, depth: Int) -> String {
        let role = role ?? "nil"
        let subrole = subrole ?? "nil"
        return "\(prefix)[depth=\(depth)] role=\(role) subrole=\(subrole) settable=\(isValueSettable) selectedTextSettable=\(isSelectedTextSettable) selectedTextRangeSettable=\(isSelectedTextRangeSettable) valueLength=\(stringValueLength) selection=\(hasSelectionRange)"
    }

    private func redactedTreeSummary(maxDepth: Int, maxVisited: Int) -> String {
        var queue: [(element: SystemAXElement, depth: Int)] = [(self, 0)]
        var visited = 0
        var summaries: [String] = []
        var seenHashes = Set<CFHashCode>()

        while inspectionIsValid, queue.isEmpty == false, visited < maxVisited {
            let current = queue.removeFirst()
            let hash = CFHash(current.element.axElement)
            guard seenHashes.contains(hash) == false else {
                continue
            }
            seenHashes.insert(hash)
            visited += 1
            summaries.append(current.element.redactedAXSummary(prefix: "node", depth: current.depth))

            guard current.depth < maxDepth else {
                continue
            }
            queue.append(contentsOf: current.element.children.map { ($0, current.depth + 1) })
        }

        return summaries.joined(separator: " > ")
    }

    fileprivate var stringValueLength: Int {
        guard let value = try? stringValue() else {
            return -1
        }
        return value.utf16.count
    }

    private var hasSelectionRange: Bool {
        (try? selectedTextRange()) != nil
    }

}
