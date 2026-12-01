import Foundation

struct BufferManager {
    private(set) var currentToken = ""

    static let wordBoundaryCharacters = CharacterSet.whitespacesAndNewlines.union(
        CharacterSet(charactersIn: "!?()/")
    )

    mutating func consume(_ event: NormalizedInputEvent) -> BufferMutationOutcome {
        switch event {
        case let .text(value):
            currentToken.append(value)
            return BufferMutationOutcome(currentToken: currentToken, completedToken: nil)
        case .backspace:
            if currentToken.isEmpty == false {
                currentToken.removeLast()
            }
            return BufferMutationOutcome(currentToken: currentToken, completedToken: nil)
        case .delimiter:
            let completed = currentToken.isEmpty ? nil : currentToken
            currentToken = ""
            return BufferMutationOutcome(currentToken: currentToken, completedToken: completed)
        case .navigation, .paste, .reset, .escape, .undoCorrection:
            currentToken = ""
            return BufferMutationOutcome(currentToken: currentToken, completedToken: nil)
        }
    }

    // Keep ambiguous punctuation buffered in case another keystroke supersedes the pending correction.
    func punctuationBoundary(after event: NormalizedInputEvent) -> (token: String, mark: String)? {
        guard case let .text(mark) = event, mark == "," || mark == ".",
              currentToken.count > 1,
              ObservedTokenLayoutPolicy.containsCyrillicLetter(currentToken)
        else { return nil }
        return (String(currentToken.dropLast()), mark)
    }

    static func isWordBoundary(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { wordBoundaryCharacters.contains($0) }
    }
}
