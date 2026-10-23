import Foundation

struct AppLayoutRuleStore {
    private let defaults: UserDefaults
    private let key = "TypeSwitch.AppLayoutRules"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func rules() -> [AppLayoutRule] {
        guard let data = defaults.data(forKey: key),
              let rules = try? JSONDecoder().decode([AppLayoutRule].self, from: data)
        else { return [] }
        return rules.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func upsert(_ rule: AppLayoutRule) {
        guard !rule.bundleID.isEmpty, !rule.sourceID.isEmpty else { return }
        save(rules().filter { $0.bundleID != rule.bundleID } + [rule])
    }

    func remove(bundleID: String) {
        save(rules().filter { $0.bundleID != bundleID })
    }

    private func save(_ rules: [AppLayoutRule]) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: key)
    }
}
