import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum OperatingMode: String {
        case starting
        case permissionsRequired
        case ready
        case monitoring
        case blocked
    }

    enum MonitoringState {
        case stopped
        case starting
        case active
        case failed
    }

    var permissionState: PermissionState = .unknown
    var operatingMode: OperatingMode = .starting
    var monitoringState: MonitoringState = .stopped
    var statusMessage = "Starting KeymapShift..."
    var autoFixEnabled = true
    var soundFeedbackEnabled = true
    var diagnosticsEnabled = false
    var toggleAutoFixHotkey = HotkeyShortcut.defaultToggleAutoFix
    var inputSourceOptions: [InputSourceOption] = []
    var availableLayouts: [KeyboardLayout] = []
    var participatingLayouts: Set<KeyboardLayout> = []
    var preferredInputSourceIDs: [KeyboardLayout: String] = [:]
    var dictionaryCoverageDescription = "Loading local dictionaries…"
    var currentBundleID: String?
    var currentContextDescription = "No focused text input detected."
    var focusedElementDiagnosticSummary = "No focused AX diagnostic captured yet."
    var supportedContextDescription = "Auto-fix runs in ordinary editable fields unless the app is ignored."
    var ignoredApps: [AppPolicy] = []
    var appLayoutRules: [AppLayoutRule] = []
    var appLayoutRuleMessage: String?
    var pendingLearningCandidate: PendingLearningCandidate?
    var learnedCorrections: [CorrectionDictionaryEntry] = []
    var correctionExceptions: [CorrectionException] = []
    var diagnostics: [DiagnosticEvent] = []

    var permissionSummary: String {
        permissionState.summary
    }

    var switcherNeedsAttention: Bool {
        !permissionState.isReadyForManualCorrection || monitoringState == .failed
    }

    var switcherStatusTitle: String {
        if !permissionState.isReadyForManualCorrection { return "Switcher: Permissions Required" }
        switch monitoringState {
        case .stopped, .starting: return "Switcher: Starting…"
        case .failed: return "Switcher: Monitoring Unavailable"
        case .active: return autoFixEnabled ? "Switcher: ON" : "Switcher: OFF"
        }
    }

    var switcherToolTip: String {
        if !permissionState.isReadyForManualCorrection {
            return "\(AppConstants.applicationName) — \(permissionState.missingSummary). Open Settings to restore access."
        }
        if monitoringState != .active { return "\(AppConstants.applicationName) — \(switcherStatusTitle)" }
        return autoFixEnabled
            ? "\(AppConstants.applicationName) — Auto-Fix On. Right-click to turn it off."
            : "\(AppConstants.applicationName) — Auto-Fix Off. Right-click to turn it on."
    }

    func updateDiagnostics(_ events: [DiagnosticEvent]) {
        diagnostics = events
    }
}
