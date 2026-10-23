/// Consumes each window transition once, including refused transitions. Input-source
/// changes and text-field focus changes must not reapply an application's rule.
struct AppLayoutActivationPolicy<Window: Equatable> {
    private var previousBundleID: String?
    private var previousWindow: Window?

    mutating func sourceToSelect(
        bundleID: String?,
        window: Window?,
        rules: [AppLayoutRule],
        isSensitive: Bool,
        applyRule: Bool = true
    ) -> String? {
        let changed = previousBundleID != bundleID || previousWindow != window
        previousBundleID = bundleID
        previousWindow = window
        guard changed, applyRule, !isSensitive, let bundleID, window != nil else { return nil }
        return rules.first { $0.bundleID == bundleID }?.sourceID
    }
}
