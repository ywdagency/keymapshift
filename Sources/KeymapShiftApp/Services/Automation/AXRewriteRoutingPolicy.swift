import Foundation

enum AXRewriteRoutingPolicy {
    private static let chromiumBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.canary"
    ]

    // ChatGPT's composer exposes an AXTextArea that accepts text mutations
    // but can return a stale value immediately afterward. Avoid AX mutation
    // there and use the bounded fallback after the safety gates.
    private static let chatGPTBundleIDs: Set<String> = [
        "com.openai.codex",
        "com.openai.chat"
    ]

    static func useBoundedFallback(
        bundleID: String,
        controlKind: AppContext.ControlKind,
        element: AXElementProtocol,
        observedToken: String?,
        delimiter: RewriteDelimiter
    ) throws -> Bool {
        let role = element.role
        let isMessagingField = bundleID == "com.tinyspeck.slackmacgap" && role == "AXTextArea"

        guard controlKind == .nativeTextInput, isMessagingField, element.subrole == nil else {
            return requiresBoundedFallback(bundleID: bundleID, controlKind: controlKind, accessibilityRole: role)
        }

        // A physical Return or Tab could submit the draft or move focus.
        // Refuse before switching layouts or posting any key, including on undo.
        guard let observedToken, !observedToken.isEmpty,
              delimiter.original.count == 1, delimiter.replacement.count == 1,
              !(delimiter.original + delimiter.replacement).unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let value = try? element.stringValue(),
              let caret = try? element.selectedTextRange(), caret.length == 0
        else { throw AXElementError.staleValue }

        let observed = observedToken + delimiter.original
        _ = try AXRewriteEngine.observedRange(for: observed, in: value, endingAt: caret.location)
        return true
    }

    static func requiresBoundedFallback(
        bundleID: String,
        controlKind: AppContext.ControlKind,
        accessibilityRole: String? = nil
    ) -> Bool {
        if chromiumBundleIDs.contains(bundleID) {
            switch controlKind {
            case .browserTextInput, .browserTextArea, .browserContentEditable:
                return true
            case .nativeTextInput, .terminal, .secureTextField, .unknown:
                return false
            }
        }

        return chatGPTBundleIDs.contains(bundleID)
            && controlKind == .nativeTextInput
            && accessibilityRole == "AXTextArea"
    }
}
