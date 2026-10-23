/// Consumes each window transition once, including refused transitions. Input-source
/// changes and text-field focus changes must not reapply an application's rule.
/// Unconfigured apps recover their last source without persisting an activity history.
struct AppLayoutActivationPolicy<Window: Equatable> {
    private var previousBundleID: String?
    private var previousWindow: Window?
    private var rememberedSources: [String: String] = [:]
    private var rememberedApplications: [String] = []
    private var remembersSources = false

    func shouldObserve(bundleID: String, rules: [AppLayoutRule]) -> Bool {
        !rules.isEmpty && (rememberedSources[bundleID] != nil
            || rules.contains { $0.bundleID == bundleID })
    }

    /// Call only with the currently frontmost application's source. In particular,
    /// a delayed source notification must not overwrite the app that just lost focus.
    mutating func rememberSource(_ sourceID: String?, for bundleID: String?) {
        guard remembersSources, let bundleID, bundleID == previousBundleID,
              let sourceID, !sourceID.isEmpty else { return }
        if rememberedSources[bundleID] == nil {
            if rememberedApplications.count == 128 {
                rememberedSources.removeValue(forKey: rememberedApplications.removeFirst())
            }
            rememberedApplications.append(bundleID)
        }
        rememberedSources[bundleID] = sourceID
    }

    mutating func sourceToSelect(
        bundleID: String?,
        window: Window?,
        rules: [AppLayoutRule],
        isSensitive: Bool,
        applyRule: Bool = true,
        currentSourceID: String? = nil
    ) -> String? {
        let changedApplication = previousBundleID != bundleID
        let hadWindow = previousWindow != nil
        let changed = previousBundleID != bundleID || previousWindow != window
        previousBundleID = bundleID
        previousWindow = window
        remembersSources = !rules.isEmpty
        if !remembersSources {
            rememberedSources.removeAll()
            rememberedApplications.removeAll()
        } else if !applyRule || (!changedApplication && hadWindow)
                    || bundleID.map({ rememberedSources[$0] == nil }) == true {
            // On app entry, the current global source may still belong to the
            // outgoing app. Keep a known return source, even through a no-window
            // notification before the returning app's window becomes active.
            rememberSource(currentSourceID, for: bundleID)
        }
        guard changed, applyRule, !isSensitive, let bundleID, window != nil else { return nil }
        if let rule = rules.first(where: { $0.bundleID == bundleID }) { return rule.sourceID }
        guard let remembered = rememberedSources[bundleID], remembered != currentSourceID else { return nil }
        return remembered
    }
}
