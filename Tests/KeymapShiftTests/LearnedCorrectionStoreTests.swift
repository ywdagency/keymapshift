import Foundation
import Testing
@testable import KeymapShiftApp

@Test
func learnedCorrectionStorePersistsDeduplicatesAndRemoves() {
    let fixture = IsolatedUserDefaults()
    let store = LearnedCorrectionStore(defaults: fixture.defaults)
    let original = makeLearnedEntry(correctToken: "йячм")
    let replacement = makeLearnedEntry(correctToken: "пример")

    store.add(original)
    store.add(replacement)

    #expect(store.entries() == [replacement])
    #expect(store.lookup("QZXV", currentLayout: .usEnglish) == replacement)
    #expect(store.lookup("qzxv", currentLayout: .russian) == nil)

    store.remove(id: replacement.id)
    #expect(store.entries().isEmpty)
}

@Test
func dictionaryStoreReadsLearnedCorrections() {
    let fixture = IsolatedUserDefaults()
    let learnedStore = LearnedCorrectionStore(defaults: fixture.defaults)
    let entry = makeLearnedEntry(correctToken: "йячм")
    learnedStore.add(entry)

    let dictionaryStore = CorrectionDictionaryStore(learnedStore: learnedStore)

    #expect(dictionaryStore.lookup("qzxv", currentLayout: .usEnglish)?.correctToken == "йячм")
}

@Test
func pendingLearningCandidateExpires() {
    let pending = PendingLearningCandidate(
        entry: makeLearnedEntry(correctToken: "йячм"),
        frontmostBundleID: "com.example.App",
        expiresAt: Date(timeIntervalSinceNow: -1)
    )

    #expect(pending.isExpired)
}

@Test
func renamedAppReadsTypeSwitchPreferences() throws {
    let fixture = IsolatedUserDefaults()
    let defaults = fixture.defaults
    let entry = makeLearnedEntry(correctToken: "пример")
    let exception = CorrectionException(token: "ABC", layout: .usEnglish)
    defaults.set(false, forKey: "TypeSwitch.Settings.AutoFixEnabled")
    defaults.set(try JSONEncoder().encode([entry]), forKey: "TypeSwitch.LearnedCorrections.v1")
    defaults.set(try JSONEncoder().encode([exception]), forKey: "TypeSwitch.CorrectionExceptions.v1")

    #expect(!AppSettingsStore(defaults: defaults).autoFixEnabled())
    #expect(LearnedCorrectionStore(defaults: defaults).entries() == [entry])
    #expect(CorrectionExceptionStore(defaults: defaults).entries() == [exception])
}

private func makeLearnedEntry(correctToken: String) -> CorrectionDictionaryEntry {
    CorrectionDictionaryEntry(
        wrongToken: "qzxv",
        correctToken: correctToken,
        targetLayout: .russian,
        sourceLayout: .usEnglish,
        layoutPair: .usRussian,
        language: .russian,
        source: "user-learned"
    )
}
