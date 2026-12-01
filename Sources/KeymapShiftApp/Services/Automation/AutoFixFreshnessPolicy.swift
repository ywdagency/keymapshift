import Foundation

struct AutoFixFreshnessPolicy {
    static func isFresh(scheduledSequence: UInt64, latestSequence: UInt64) -> Bool {
        scheduledSequence == latestSequence
    }
}

struct ObservedTokenLayoutPolicy {
    private static let latinLetters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
    )
    private static let cyrillicLetters = CharacterSet(
        charactersIn: "абвгдеёжзийклмнопрстуфхцчшщъыьэюяіїєґАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯІЇЄҐ"
    )

    static func containsCyrillicLetter(_ token: String) -> Bool {
        token.rangeOfCharacter(from: cyrillicLetters) != nil
    }

    static func isConsistent(_ token: String, with layout: KeyboardLayout) -> Bool {
        switch layout {
        case .usEnglish:
            containsCyrillicLetter(token) == false
        case .russian, .ukrainian:
            token.rangeOfCharacter(from: latinLetters) == nil
        }
    }
}
