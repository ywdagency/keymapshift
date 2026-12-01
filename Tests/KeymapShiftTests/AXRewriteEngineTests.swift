import ApplicationServices
import Testing
@testable import KeymapShiftApp

private final class FakeAXElement: AXElementProtocol {
    var identifier: String?
    var role: String?
    var subrole: String?
    var isValueSettable: Bool
    var value: String?
    var selected: String?
    var range: CFRange?
    var ignoresWrites = false
    var isSelectedTextSettable = false
    var isSelectedTextRangeSettable = true
    var stringValueWriteCount = 0
    var selectedTextWriteCount = 0

    init(value: String?, selected: String? = nil, range: CFRange? = nil, isValueSettable: Bool = true, role: String? = nil, subrole: String? = nil) {
        self.value = value
        self.selected = selected
        self.range = range
        self.isValueSettable = isValueSettable
        self.role = role
        self.subrole = subrole
    }

    func stringValue() throws -> String? { value }
    func selectedText() throws -> String? {
        if let selected { return selected }
        guard let value, let range, let substring = AXRewriteEngine.range(from: range, in: value) else { return nil }
        return String(value[substring])
    }
    func selectedTextRange() throws -> CFRange? { range }
    func setStringValue(_ value: String) throws {
        stringValueWriteCount += 1
        if ignoresWrites == false {
            self.value = value
        }
    }
    func setSelectedText(_ replacement: String) throws {
        guard isSelectedTextSettable,
              let value,
              let range,
              let replacementRange = AXRewriteEngine.range(from: range, in: value)
        else {
            throw AXElementError.unsupported
        }
        selectedTextWriteCount += 1
        self.value = value.replacingCharacters(in: replacementRange, with: replacement)
        self.range = CFRange(location: range.location + replacement.utf16.count, length: 0)
    }
    func setSelectedTextRange(_ range: CFRange) throws { self.range = range }
}

@Test
func replacesSelectedText() throws {
    let element = FakeAXElement(value: "hello world", selected: "world", range: CFRange(location: 6, length: 5))
    let engine = AXRewriteEngine()
    try engine.replaceSelectedText(in: element, replacement: "мир")
    #expect(element.value == "hello мир")
}

@Test
func replacesLastWordAtCaret() throws {
    let element = FakeAXElement(value: "hello ", range: CFRange(location: 6, length: 0))
    let engine = AXRewriteEngine()
    try engine.replaceLastWordAtCaret(in: element, replacement: "привет")
    #expect(element.value == "привет ")
    #expect(element.range?.location == 7)
}

@Test
func replacesLastWordAtEndOfValue() throws {
    let element = FakeAXElement(value: "hello", range: CFRange(location: 5, length: 0))
    let engine = AXRewriteEngine()
    try engine.replaceLastWordAtCaret(in: element, replacement: "привет")
    #expect(element.value == "привет")
    #expect(element.range?.location == 6)
}

@Test
func browserRewriteUsesSelectedTextWithoutWritingWholeValue() throws {
    let element = FakeAXElement(
        value: "before ghbdtn ",
        range: CFRange(location: 14, length: 0),
        role: kAXTextAreaRole as String
    )
    element.isSelectedTextSettable = true

    try AXRewriteEngine().replaceLastWordAtCaret(
        in: element,
        replacement: "привет",
        observedToken: "ghbdtn",
        strategy: .selectedTextOnly
    )

    #expect(element.value == "before привет ")
    #expect(element.stringValueWriteCount == 0)
    #expect(element.selectedTextWriteCount == 1)
    #expect(element.range?.location == 14)
    #expect(element.range?.length == 0)
}

@Test
func browserRewriteRefusesBeforeMutationWhenSelectedTextIsNotWritable() {
    let element = FakeAXElement(
        value: "ghbdtn ",
        range: CFRange(location: 7, length: 0),
        role: kAXTextAreaRole as String
    )

    #expect(throws: AXElementError.unsupported) {
        try AXRewriteEngine().replaceLastWordAtCaret(
            in: element,
            replacement: "привет",
            observedToken: "ghbdtn",
            strategy: .selectedTextOnly
        )
    }
    #expect(element.value == "ghbdtn ")
    #expect(element.stringValueWriteCount == 0)
}

@Test
func replacesObservedSuffixWhenCaretRangeIsOutOfValueBounds() throws {
    let element = FakeAXElement(value: "ghbdtn", range: CFRange(location: 20, length: 0))
    let engine = AXRewriteEngine()
    try engine.replaceLastWordAtCaret(in: element, replacement: "привет", observedToken: "ghbdtn")
    #expect(element.value == "привет")
}

@Test
func replacesObservedSuffixBeforeTrailingBoundary() throws {
    let element = FakeAXElement(value: "ghbdtn ", range: CFRange(location: 20, length: 0))
    let engine = AXRewriteEngine()
    try engine.replaceLastWordAtCaret(in: element, replacement: "привет", observedToken: "ghbdtn")
    #expect(element.value == "привет ")
    #expect(element.range?.location == 7)
}

@Test
func refusesStaleObservedTokenBeforeMutation() {
    let element = FakeAXElement(value: "hello ", range: CFRange(location: 6, length: 0))

    #expect(throws: AXElementError.staleValue) {
        try AXRewriteEngine().replaceLastWordAtCaret(
            in: element,
            replacement: "hello",
            observedToken: "руддщ"
        )
    }
    #expect(element.value == "hello ")
    #expect(element.stringValueWriteCount == 0)
}

@Test
func replacesObservedSuffixWithAmbiguousTrailingPunctuationBeforeWhitespace() throws {
    let element = FakeAXElement(value: "ghbdtn. ", range: CFRange(location: 8, length: 0))
    let engine = AXRewriteEngine()
    try engine.replaceLastWordAtCaret(in: element, replacement: "привет.", observedToken: "ghbdtn.")
    #expect(element.value == "привет. ")
    #expect(element.range?.location == 8)
}

@Test
func refusesLastWordRangeInEmptyValue() {
    #expect(AXRewriteEngine.lastWordRange(in: "", caretLocation: 0) == nil)
}

@Test
func refusesMissingSelectionForSelectedRewrite() {
    let element = FakeAXElement(value: "hello", range: nil)
    let engine = AXRewriteEngine()
    #expect(throws: AXElementError.missingSelection) {
        try engine.replaceSelectedText(in: element, replacement: "привет")
    }
}

@Test
func refusesReadOnlyFields() {
    let element = FakeAXElement(value: "hello", range: CFRange(location: 5, length: 0), isValueSettable: false)
    let engine = AXRewriteEngine()
    #expect(throws: AXElementError.notWritable) {
        try engine.replaceLastWordAtCaret(in: element, replacement: "привет")
    }
}

@Test
func refusesBeforeMutationWhenCaretCannotBeRestored() {
    let element = FakeAXElement(value: "ghbdtn ", range: CFRange(location: 7, length: 0))
    element.isSelectedTextRangeSettable = false

    #expect(throws: AXElementError.notWritable) {
        try AXRewriteEngine().replaceLastWordAtCaret(
            in: element,
            replacement: "привет",
            observedToken: "ghbdtn"
        )
    }
    #expect(element.value == "ghbdtn ")
    #expect(element.stringValueWriteCount == 0)
}

@Test
func refusesToReportSuccessWhenAxDoesNotConfirmTheWrite() {
    let element = FakeAXElement(value: "ghbdtn", range: CFRange(location: 6, length: 0))
    element.ignoresWrites = true
    let engine = AXRewriteEngine()

    #expect(throws: AXElementError.verificationFailed) {
        try engine.replaceLastWordAtCaret(in: element, replacement: "привет")
    }
}

@Test
func replacesAndRestoresWordAndPunctuationAtCaret() throws {
    for strategy in [AXLastWordRewriteStrategy.selectedTextOnly, .valueReplacement] {
        let element = FakeAXElement(value: "🙂 руддщ, tail", range: CFRange(location: 9, length: 0))
        element.isSelectedTextSettable = true
        let mapper = LayoutMapper()
        let delimiter = RewriteDelimiter(
            original: ",", replacement: mapper.mapTrailingPunctuation(",", from: .russian, to: .usEnglish)
        )
        let engine = AXRewriteEngine()
        try engine.replaceLastWordAtCaret(in: element, replacement: "hello", observedToken: "руддщ",
                                          delimiter: delimiter, strategy: strategy)
        #expect(element.value == "🙂 hello? tail")
        #expect(element.range?.location == 9)
        try engine.replaceLastWordAtCaret(in: element, replacement: "руддщ", observedToken: "hello",
                                          delimiter: delimiter.reversed, strategy: strategy)
        #expect(element.value == "🙂 руддщ, tail")
        #expect(element.range?.location == 9)
    }
}

@Test
func refusesToMapPunctuationWhenWordOrMarkDiffersAtCaret() {
    let delimiter = RewriteDelimiter(original: ",", replacement: "?")
    for value in ["руддщ.", "хруддщ,", "другое,"] {
        let element = FakeAXElement(value: value, range: CFRange(location: value.utf16.count, length: 0))
        #expect(throws: AXElementError.staleValue) {
            try AXRewriteEngine().replaceLastWordAtCaret(in: element, replacement: "hello", observedToken: "руддщ",
                                                         delimiter: delimiter)
        }
        #expect(element.stringValueWriteCount == 0)
    }
}

@Test
func slackFallbackRequiresExactWordAndDelimiterAtCaret() throws {
    let bundle = "com.tinyspeck.slackmacgap"
    let role = "AXTextArea"
    let prefix = "🙂 before "
    let element = FakeAXElement(value: nil, role: role)
    func route(_ token: String, _ mark: String) throws -> Bool {
        try AXRewriteRoutingPolicy.useBoundedFallback(
            bundleID: bundle, controlKind: .nativeTextInput, element: element,
            observedToken: token, delimiter: RewriteDelimiter(original: mark, replacement: mark)
        )
    }
    for token in ["ghbdtn", "привет"] {
        let left = prefix + token + " "
        element.value = left + "after"
        element.range = CFRange(location: left.utf16.count, length: 0)
        #expect(try route(token, " "))
        #expect(throws: AXElementError.staleValue) { try route(token, "!") }
        #expect(throws: AXElementError.staleValue) { try route(String(token.dropFirst()), " ") }
        element.range = CFRange(location: prefix.utf16.count, length: 0)
        #expect(throws: AXElementError.staleValue) { try route(token, " ") }
        element.range = CFRange(location: left.utf16.count, length: 1)
        #expect(throws: AXElementError.staleValue) { try route(token, " ") }
    }
    for mark in ["\n", "\t"] {
        element.value = "ghbdtn" + mark
        element.range = CFRange(location: 7, length: 0)
        #expect(throws: AXElementError.staleValue) { try route("ghbdtn", mark) }
    }
    element.value = nil
    #expect(throws: AXElementError.staleValue) { try route("ghbdtn", " ") }
    element.role = "AXComboBox"
    #expect(try !route("ghbdtn", " "))
    #expect(element.stringValueWriteCount == 0)
    #expect(element.selectedTextWriteCount == 0)
}

@Test
func messagesReplacesOnlyTheVerifiedSelectionWithOneInput() throws {
    let element = FakeAXElement(value: "Ghbdtn next", range: CFRange(location: 7, length: 0), role: "AXTextField")
    element.identifier = "messageBodyField"
    element.isSelectedTextSettable = true
    var posts = 0
    func rewrite(_ token: String, _ replacement: String) throws {
        try MessagesComposerRewrite.replace(in: element, token: token, replacement: replacement,
            delimiter: RewriteDelimiter(original: " ", replacement: " "), canContinue: { true }, postText: { text in
                posts += 1
                try? element.setSelectedText(text)
                return true
            })
    }
    try rewrite("ghbdtn", "привет")
    #expect(element.value == "привет next")
    try rewrite("привет", "ghbdtn")
    #expect(element.value == "ghbdtn next")
    for stale in ["GHbdtn next", "Ghbdnx next", "Ghbdtn!next"] {
        element.value = stale
        #expect(throws: AXElementError.staleValue) { try rewrite("ghbdtn", "привет") }
    }
    element.value = "x Ghbdtn next"
    element.range = CFRange(location: 9, length: 0)
    #expect(throws: AXElementError.staleValue) { try rewrite("ghbdtn", "привет") }
    #expect(posts == 2)
    #expect(element.stringValueWriteCount == 0)
}

@Test
func messagesRestoresTheCaretWhenReplacementCannotBePosted() {
    let element = FakeAXElement(value: "ghbdtn ", range: CFRange(location: 7, length: 0), role: "AXTextField")
    element.identifier = "messageBodyField"
    #expect(throws: AXElementError.verificationFailed) {
        try MessagesComposerRewrite.replace(in: element, token: "ghbdtn", replacement: "привет",
            delimiter: RewriteDelimiter(original: " ", replacement: " "), canContinue: { true }, postText: { _ in false })
    }
    #expect(element.value == "ghbdtn ")
    #expect(element.range?.location == 7)
    #expect(element.range?.length == 0)
}

@Test
func messagesNeverPostsToAnotherFieldOrAcrossAControlDelimiter() {
    let element = FakeAXElement(value: "ghbdtn ", range: CFRange(location: 7, length: 0), role: "AXTextField")
    for (identifier, mark) in [("To:", " "), ("messageBodyField", "\n"), ("messageBodyField", "\t")] {
        element.identifier = identifier
        #expect(throws: AXElementError.staleValue) {
            try MessagesComposerRewrite.replace(in: element, token: "ghbdtn", replacement: "привет",
                delimiter: RewriteDelimiter(original: mark, replacement: mark), canContinue: { true },
                postText: { _ in Issue.record("Posted to an ineligible Messages field"); return false })
        }
    }
}
