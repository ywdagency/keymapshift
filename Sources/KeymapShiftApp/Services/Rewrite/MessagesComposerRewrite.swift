import CoreGraphics
import Foundation

enum MessagesComposerRewrite {
    static let bundleID = "com.apple.MobileSMS"

    static func replace(
        in element: AXElementProtocol, token: String?, replacement: String, delimiter: RewriteDelimiter,
        canContinue: () -> Bool, postText: (String) -> Bool = postUnicodeText
    ) throws {
        guard element.role == "AXTextField", element.identifier == "messageBodyField",
              element.subrole == nil, element.isSelectedTextRangeSettable,
              let token, !token.isEmpty, !replacement.isEmpty,
              delimiter.original.count == 1, delimiter.replacement.count == 1,
              !(token + replacement + delimiter.original + delimiter.replacement).unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let value = try element.stringValue(), let caret = try element.selectedTextRange(),
              caret.length == 0 else { throw AXElementError.staleValue }

        let original = token + delimiter.original
        let insertion = replacement + delimiter.replacement
        guard max(original.utf16.count, insertion.utf16.count) <= 64 else { throw AXElementError.invalidRange }
        let range: Range<String.Index>
        if let exact = try? AXRewriteEngine.observedRange(for: original, in: value, endingAt: caret.location) {
            range = exact
        } else {
            // Messages can capitalize the first character of a draft when Space commits it.
            guard let first = token.first, first.isLowercase, caret.location == original.utf16.count
            else { throw AXElementError.staleValue }
            let capitalized = first.uppercased() + String(token.dropFirst()) + delimiter.original
            guard capitalized.utf16.count == original.utf16.count, capitalized.count == original.count
            else { throw AXElementError.staleValue }
            range = try AXRewriteEngine.observedRange(for: capitalized, in: value, endingAt: caret.location)
        }

        let nsRange = NSRange(range, in: value)
        let expected = value.replacingCharacters(in: range, with: insertion)
        guard canContinue() else { throw AXElementError.staleValue }
        try element.setSelectedTextRange(CFRange(location: nsRange.location, length: nsRange.length))
        var posted = false
        defer {
            if !posted, canContinue(), (try? element.stringValue()) == value,
               let selection = try? element.selectedTextRange(),
               selection.location == nsRange.location, selection.length == nsRange.length {
                try? element.setSelectedTextRange(caret)
            }
        }

        guard let selection = try element.selectedTextRange(), selection.location == nsRange.location,
              selection.length == nsRange.length, try element.selectedText() == String(value[range]),
              try element.stringValue() == value, canContinue() else { throw AXElementError.staleValue }
        posted = postText(insertion)
        guard posted else { throw AXElementError.verificationFailed }

        // Posting is asynchronous. Keep the input queue held until Messages confirms delivery.
        let deadline = ProcessInfo.processInfo.systemUptime + 0.15
        repeat {
            guard canContinue() else { break }
            if try element.stringValue() == expected, let end = try element.selectedTextRange(),
               end.length == 0, end.location == nsRange.location + insertion.utf16.count { return }
            Thread.sleep(forTimeInterval: 0.005)
        } while ProcessInfo.processInfo.systemUptime < deadline
        throw AXElementError.verificationFailed
    }

    private static func postUnicodeText(_ text: String) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return false }
        let units = Array(text.utf16)
        for event in [down, up] {
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: AppConstants.syntheticEventMarker)
            units.withUnsafeBufferPointer {
                event.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress)
            }
            event.post(tap: .cghidEventTap)
        }
        return true
    }
}
