import Foundation
import Testing
@testable import TypeSwitchApp

private let resolveRule = AppLayoutRule(bundleID: "com.example.Resolve", displayName: "DaVinci Resolve",
                                        sourceID: AppConstants.usEnglishSourceID, sourceName: "ABC")

@Test
func appLayoutRulesPersistUpdateWithoutDuplicatesAndRemoveIndependently() {
    let fixture = IsolatedUserDefaults()
    let store = AppLayoutRuleStore(defaults: fixture.defaults)
    #expect(store.rules().isEmpty)
    store.upsert(resolveRule)
    var updated = resolveRule
    updated.sourceID = AppConstants.russianSourceID
    updated.sourceName = "Russian"
    store.upsert(updated)
    let other = AppLayoutRule(bundleID: "com.example.Other", displayName: "Another App",
                              sourceID: "custom.layout", sourceName: "Custom")
    store.upsert(other)
    #expect(AppLayoutRuleStore(defaults: fixture.defaults).rules() == [other, updated])
    store.remove(bundleID: resolveRule.bundleID)
    #expect(store.rules() == [other])
    store.remove(bundleID: other.bundleID)
    #expect(store.rules().isEmpty)
}

@Test
func appLayoutRulesHandleCorruptStorageAndRejectEmptyIdentities() {
    let fixture = IsolatedUserDefaults()
    fixture.defaults.set(Data("invalid".utf8), forKey: "TypeSwitch.AppLayoutRules")
    let store = AppLayoutRuleStore(defaults: fixture.defaults)
    #expect(store.rules().isEmpty)
    store.upsert(AppLayoutRule(bundleID: "", displayName: "Invalid", sourceID: "x", sourceName: "X"))
    store.upsert(AppLayoutRule(bundleID: "app", displayName: "Invalid", sourceID: "", sourceName: "X"))
    #expect(store.rules().isEmpty)
}

@Test
func windowRuleWaitsForAnActiveWindowAndReappliesOnReturn() {
    var policy = AppLayoutActivationPolicy<Int>()
    let rules = [resolveRule]
    // A running application without an active window is insufficient.
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: nil, rules: rules, isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: rules, isSensitive: false) == resolveRule.sourceID)
    // Repeated notifications, including after a manual language switch, do not reapply.
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: rules, isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: "com.example.Other", window: 2, rules: rules, isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: rules, isSensitive: false) == resolveRule.sourceID)
}

@Test
func windowRuleHandlesNewWindowsAndReopeningInTheSameApplication() {
    var policy = AppLayoutActivationPolicy<Int>()
    let source = resolveRule.sourceID
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: [resolveRule], isSensitive: false) == source)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule], isSensitive: false) == source)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: nil, rules: [resolveRule], isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule], isSensitive: false) == source)
}

@Test
func windowRuleRefusalsAndStartupBaselineDoNotCauseDelayedSwitches() {
    var policy = AppLayoutActivationPolicy<Int>()
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: [resolveRule], isSensitive: false, applyRule: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: [resolveRule], isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule], isSensitive: true) == nil)
    // Leaving a secure field does not count as a new window activation.
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule], isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: nil, window: nil, rules: [resolveRule], isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule], isSensitive: false) == resolveRule.sourceID)
}

@Test
func changingOrRemovingARuleDoesNotSwitchUntilTheNextWindowTransition() {
    var policy = AppLayoutActivationPolicy<Int>()
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: [], isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: [resolveRule], isSensitive: false) == nil)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule], isSensitive: false) == resolveRule.sourceID)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 3, rules: [], isSensitive: false) == nil)
}

@Test
func returningFromResolveRestoresTheOtherApplicationsSource() {
    var policy = AppLayoutActivationPolicy<Int>()
    let other = "com.example.Editor"
    let rules = [resolveRule]
    #expect(policy.sourceToSelect(bundleID: other, window: nil, rules: rules, isSensitive: false,
                                 applyRule: false, currentSourceID: "ru") == nil)
    #expect(policy.shouldObserve(bundleID: other, rules: rules))
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 1, rules: rules,
                                 isSensitive: false, currentSourceID: "ru") == resolveRule.sourceID)
    policy.rememberSource(resolveRule.sourceID, for: resolveRule.bundleID)
    #expect(policy.sourceToSelect(bundleID: other, window: 2, rules: rules, isSensitive: false,
                                 currentSourceID: resolveRule.sourceID) == "ru")
    policy.rememberSource("ru", for: other)
    #expect(policy.sourceToSelect(bundleID: other, window: 2, rules: rules, isSensitive: false,
                                 currentSourceID: "ru") == nil)
}

@Test
func returnSourceSurvivesAnActivationWithoutAWindow() {
    var policy = AppLayoutActivationPolicy<Int>()
    let rules = [resolveRule]
    _ = policy.sourceToSelect(bundleID: "editor", window: 1, rules: rules, isSensitive: false,
                              applyRule: false, currentSourceID: "ru")
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: rules, isSensitive: false,
                              currentSourceID: "ru")
    policy.rememberSource("en", for: resolveRule.bundleID)
    #expect(policy.sourceToSelect(bundleID: "editor", window: nil, rules: rules, isSensitive: false,
                                 currentSourceID: "en") == nil)
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: rules, isSensitive: false,
                                 currentSourceID: "en") == "ru")
}

@Test
func manualSourceChangesBelongToTheirAppAndExplicitRulesTakePriority() {
    var policy = AppLayoutActivationPolicy<Int>()
    let rules = [resolveRule]
    _ = policy.sourceToSelect(bundleID: "editor", window: 1, rules: rules, isSensitive: false,
                              applyRule: false, currentSourceID: "ru")
    policy.rememberSource("ua", for: "editor")
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: rules, isSensitive: false,
                              currentSourceID: "ua")
    policy.rememberSource("ru", for: resolveRule.bundleID)
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: rules,
                                 isSensitive: false, currentSourceID: "ru") == nil)
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: rules, isSensitive: false,
                                 currentSourceID: "ru") == "ua")
    policy.rememberSource("ua", for: "editor")
    #expect(policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: rules,
                                 isSensitive: false, currentSourceID: "ua") == resolveRule.sourceID)
}

@Test
func unconfiguredAppWindowChangesKeepTheCurrentManualSource() {
    var policy = AppLayoutActivationPolicy<Int>()
    _ = policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                              applyRule: false, currentSourceID: "ru")
    // The keyboard-source notification may not have arrived before a new window.
    #expect(policy.sourceToSelect(bundleID: "editor", window: 2, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "ua") == nil)
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 3, rules: [resolveRule],
                              isSensitive: false, currentSourceID: "ua")
    #expect(policy.sourceToSelect(bundleID: "editor", window: 2, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "en") == "ua")
}

@Test
func delayedSourceNotificationsCannotOverwriteTheOutgoingApp() {
    var policy = AppLayoutActivationPolicy<Int>()
    _ = policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                              applyRule: false, currentSourceID: "ru")
    // The frontmost app has changed, but its window activation is still queued.
    policy.rememberSource("en", for: resolveRule.bundleID)
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule],
                              isSensitive: false, currentSourceID: "en")
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "en") == "ru")
}

@Test
func rememberedSourceRefusalsAreConsumedWithoutDelayedRestoration() {
    var policy = AppLayoutActivationPolicy<Int>()
    _ = policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                              applyRule: false, currentSourceID: "ru")
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule],
                              isSensitive: false, currentSourceID: "ru")
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: true,
                                 currentSourceID: "en") == nil)
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "en") == nil)
}

@Test
func firstVisitAndBaselineRefreshNeverRestoreAnUnknownOrOldSource() {
    var policy = AppLayoutActivationPolicy<Int>()
    #expect(!policy.shouldObserve(bundleID: "editor", rules: [resolveRule]))
    #expect(policy.sourceToSelect(bundleID: "editor", window: nil, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "ru") == nil)
    #expect(policy.shouldObserve(bundleID: "editor", rules: [resolveRule]))
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                                 applyRule: false, currentSourceID: "ua") == nil)
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule],
                              isSensitive: false, currentSourceID: "ua")
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "en") == "ua")
}

@Test
func removingAllRulesClearsSessionMemoryAndDisablesRestoration() {
    var policy = AppLayoutActivationPolicy<Int>()
    _ = policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                              applyRule: false, currentSourceID: "ru")
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [], isSensitive: false,
                                 applyRule: false, currentSourceID: "en") == nil)
    policy.rememberSource("ua", for: "editor")
    #expect(!policy.shouldObserve(bundleID: "editor", rules: [resolveRule]))
    _ = policy.sourceToSelect(bundleID: resolveRule.bundleID, window: 2, rules: [resolveRule],
                              isSensitive: false, currentSourceID: "en")
    #expect(policy.sourceToSelect(bundleID: "editor", window: 1, rules: [resolveRule], isSensitive: false,
                                 currentSourceID: "en") == nil)
}

@Test
func sourceMemoryIsBoundedAndDoesNotRetainEmptySourceIDs() {
    var policy = AppLayoutActivationPolicy<Int>()
    for index in 0..<129 {
        _ = policy.sourceToSelect(bundleID: "app.\(index)", window: index, rules: [resolveRule],
                                  isSensitive: false, currentSourceID: "ru")
    }
    #expect(!policy.shouldObserve(bundleID: "app.0", rules: [resolveRule]))
    #expect(policy.shouldObserve(bundleID: "app.128", rules: [resolveRule]))
    _ = policy.sourceToSelect(bundleID: "empty", window: 200, rules: [resolveRule],
                              isSensitive: false, currentSourceID: "")
    #expect(!policy.shouldObserve(bundleID: "empty", rules: [resolveRule]))
}

@Test @MainActor
func coordinatorCreatesAndEditsAppLayoutRulesWithoutAffectingIgnoredApps() throws {
    let fixture = IsolatedUserDefaults()
    let appURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("app")
    let contents = appURL.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: appURL) }
    let plist = ["CFBundleIdentifier": resolveRule.bundleID, "CFBundleName": resolveRule.displayName]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    let model = AppModel()
    let ruleStore = AppLayoutRuleStore(defaults: fixture.defaults)
    let ignoredStore = AppPolicyStore(defaults: fixture.defaults)
    ignoredStore.upsert(bundleID: resolveRule.bundleID, displayName: resolveRule.displayName, mode: .disabled)
    let coordinator = LayoutCoordinator(appModel: model,
        inputSourceController: InputSourceController(driver: RuleInputSourceDriver()),
        appSettingsStore: AppSettingsStore(defaults: fixture.defaults), appPolicyStore: ignoredStore,
        appLayoutRuleStore: ruleStore)
    #expect(coordinator.addAppLayoutRule(at: appURL))
    #expect(model.appLayoutRules == [resolveRule])
    coordinator.setAppLayoutSource(AppConstants.russianSourceID, for: resolveRule.bundleID)
    #expect(model.appLayoutRules.first?.sourceID == AppConstants.russianSourceID)
    #expect(coordinator.addAppLayoutRule(at: appURL))
    #expect(ruleStore.rules().count == 1)
    #expect(ruleStore.rules().first?.sourceID == AppConstants.russianSourceID)
    coordinator.setAppLayoutSource("unavailable", for: resolveRule.bundleID)
    #expect(ruleStore.rules().first?.sourceID == AppConstants.russianSourceID)
    #expect(!coordinator.addAppLayoutRule(at: appURL.deletingPathExtension()))
    coordinator.removeAppLayoutRule(bundleID: resolveRule.bundleID)
    #expect(model.appLayoutRules.isEmpty)
    #expect(ignoredStore.mode(for: resolveRule.bundleID) == .disabled)
}

private struct RuleInputSourceDriver: InputSourceDriving {
    func currentSourceIdentifier() -> String? { AppConstants.russianSourceID }
    func availableSources() -> [InputSourceOption] {
        [InputSourceOption(sourceID: AppConstants.usEnglishSourceID, displayName: "ABC"),
         InputSourceOption(sourceID: AppConstants.russianSourceID, displayName: "Russian")]
    }
    func selectSource(identifier: String) -> Bool { false }
}

@Test @MainActor
func coordinatorLoadsAppLayoutRulesAtStartupWithoutOpeningSettings() async {
    let fixture = IsolatedUserDefaults()
    let store = AppLayoutRuleStore(defaults: fixture.defaults)
    store.upsert(resolveRule)
    let model = AppModel()
    let coordinator = LayoutCoordinator(appModel: model,
        permissionsController: PermissionsController(client: NoRuleTestPermissions()),
        inputSourceController: InputSourceController(driver: RuleInputSourceDriver()),
        appSettingsStore: AppSettingsStore(defaults: fixture.defaults),
        appPolicyStore: AppPolicyStore(defaults: fixture.defaults), appLayoutRuleStore: store)
    #expect(model.appLayoutRules.isEmpty)
    await coordinator.activate()
    #expect(model.appLayoutRules == [resolveRule])
    #expect(model.operatingMode == .permissionsRequired)
}

private struct NoRuleTestPermissions: PermissionsClient {
    func preflightInputMonitoring() -> Bool { false }
    func requestInputMonitoring() -> Bool { false }
    func isAccessibilityTrusted(prompt: Bool) -> Bool { false }
}
