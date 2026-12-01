import AppKit
import CoreGraphics
import Foundation

@MainActor
final class LayoutCoordinator {
    private let appModel: AppModel
    private let permissionsController: PermissionsController
    private let inputSourceController: InputSourceController
    private let focusedElementResolver: FocusedElementResolving
    private let inputMonitor: any InputMonitoring
    private let layoutMapper = LayoutMapper()
    private let inferenceEngine: LayoutInferenceEngine
    private let learnedCorrectionStore: LearnedCorrectionStore
    private let correctionExceptionStore: CorrectionExceptionStore
    private let learningCandidatePresentationPolicy: LearningCandidatePresentationPolicy
    private let diagnosticDictionaryStore: CorrectionDictionaryStore
    private let rewriteEngine: AXRewriteEngine
    private let syntheticFallbackRewriteEngine: SyntheticTextFallbackRewriting
    private let diagnosticsLogger: DiagnosticsLogger
    private let appSettingsStore: AppSettingsStore
    private let appPolicyStore: AppPolicyStore
    private let appLayoutRuleStore: AppLayoutRuleStore
    private let appWindowMonitor = AppWindowActivationMonitor()
    private var appLayoutActivationPolicy = AppLayoutActivationPolicy<AppWindowIdentity>()
    private let soundFeedbackPlayer: SoundFeedbackPlaying
    private var hotkeyManager: HotkeyManager?
    private var bufferManager = BufferManager()
    private var inputContinuity = InputEventContinuity(lastSequence: 0)
    private var languageSwitchEvidence = LanguageSwitchEvidenceTracker()
    private var inputSourceChanges = InputSourceChangeTracker()
    private var autoCorrectionUndoTracker = AutoCorrectionUndoTracker()
    private var inputObservationTask: Task<Void, Never>?
    private var inputSourceObservationTask: Task<Void, Never>?
    private var permissionObservationTask: Task<Void, Never>?
    private var permissionPollingTask: Task<Void, Never>?
    private var wakeObservationTask: Task<Void, Never>?
    private var workspaceObservationTask: Task<Void, Never>?
    private var undoTargetLayout: KeyboardLayout?
    private var hasActivated = false
    private var monitoringGeneration: UInt64 = 0
    private var lastMonitoringAttempt: TimeInterval?
    private let monitorRetryInterval: TimeInterval

    init(
        appModel: AppModel,
        permissionsController: PermissionsController = PermissionsController(),
        inputSourceController: InputSourceController = InputSourceController(),
        focusedElementResolver: FocusedElementResolving = AXFocusedElementResolver(),
        inputMonitor: any InputMonitoring = InputMonitor(),
        monitorRetryInterval: TimeInterval = 5,
        inferenceEngine: LayoutInferenceEngine? = nil,
        learnedCorrectionStore: LearnedCorrectionStore = LearnedCorrectionStore(),
        correctionExceptionStore: CorrectionExceptionStore = CorrectionExceptionStore(),
        learningCandidateWordValidator: LearningCandidateWordValidating = SystemLearningCandidateWordValidator(),
        diagnosticDictionaryStore: CorrectionDictionaryStore = CorrectionDictionaryStore(),
        rewriteEngine: AXRewriteEngine = AXRewriteEngine(),
        syntheticFallbackRewriteEngine: SyntheticTextFallbackRewriting = SyntheticTextFallbackRewriteEngine(),
        diagnosticsLogger: DiagnosticsLogger = DiagnosticsLogger(),
        appSettingsStore: AppSettingsStore = AppSettingsStore(),
        appPolicyStore: AppPolicyStore = AppPolicyStore(),
        appLayoutRuleStore: AppLayoutRuleStore = AppLayoutRuleStore(),
        soundFeedbackPlayer: SoundFeedbackPlaying = SystemSoundFeedbackPlayer()
    ) {
        self.appModel = appModel
        self.permissionsController = permissionsController
        self.inputSourceController = inputSourceController
        self.focusedElementResolver = focusedElementResolver
        self.inputMonitor = inputMonitor
        self.monitorRetryInterval = monitorRetryInterval
        self.learnedCorrectionStore = learnedCorrectionStore
        self.correctionExceptionStore = correctionExceptionStore
        self.learningCandidatePresentationPolicy = LearningCandidatePresentationPolicy(
            validator: learningCandidateWordValidator
        )
        self.inferenceEngine = inferenceEngine ?? LayoutInferenceEngine(
            dictionaryStore: CorrectionDictionaryStore(learnedStore: learnedCorrectionStore),
            exceptionStore: correctionExceptionStore
        )
        self.diagnosticDictionaryStore = diagnosticDictionaryStore
        self.rewriteEngine = rewriteEngine
        self.syntheticFallbackRewriteEngine = syntheticFallbackRewriteEngine
        self.diagnosticsLogger = diagnosticsLogger
        self.appSettingsStore = appSettingsStore
        self.appPolicyStore = appPolicyStore
        self.appLayoutRuleStore = appLayoutRuleStore
        self.soundFeedbackPlayer = soundFeedbackPlayer
    }

    deinit {
        inputMonitor.stop()
        inputObservationTask?.cancel()
        inputSourceObservationTask?.cancel()
        permissionObservationTask?.cancel()
        permissionPollingTask?.cancel()
        wakeObservationTask?.cancel()
        workspaceObservationTask?.cancel()
    }

    func activate() async {
        guard hasActivated == false else {
            return
        }
        hasActivated = true
        diagnosticsLogger.logTrace("coordinator activationStarted")

        loadPersistedSettings()
        refreshInputSourceOptions()
        inputSourceChanges.observe(inputSourceController.currentSourceIdentifier())
        startObservingInputSourceChanges()
        startObservingPermissionChanges()
        appWindowMonitor.shouldObserve = { [weak self] bundleID in
            guard let self else { return false }
            return self.appLayoutActivationPolicy.shouldObserve(bundleID: bundleID, rules: self.appModel.appLayoutRules)
        }
        appWindowMonitor.onFocus = { [weak self] activation, applyRule in
            self?.handleAppWindowActivation(activation, applyRule: applyRule)
        }
        workspaceObservationTask = Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didActivateApplicationNotification) {
                // The focus observation below must see the real transition;
                // permission recovery must not consume it as a baseline first.
                self?.refreshPermissions(rebaselineWindow: false)
                self?.invalidateCorrectionUndo()
                _ = self?.bufferManager.consume(.reset)
                self?.appWindowMonitor.observeFrontmostApplication()
            }
        }

        installHotkeys()
        refreshPermissions()
        appWindowMonitor.observeFrontmostApplication(applyRule: false)
        diagnosticsLogger.logTrace(
            "permissions accessibility=\(appModel.permissionState.accessibility.rawValue)"
        )
    }

    func refreshPermissions(rebaselineWindow: Bool = true) {
        applyPermissionState(permissionsController.refreshState(), rebaselineWindow: rebaselineWindow)
    }

    func requestPermission(_ permission: RequiredPermission) {
        applyPermissionState(permissionsController.request(permission))
        PermissionSettingsOpener.openSettings(for: permission)
    }

    private func applyPermissionState(_ state: PermissionState, rebaselineWindow: Bool = true) {
        let wasReady = appModel.permissionState.isReadyForManualCorrection
        let accessibilityChanged = state.accessibility != appModel.permissionState.accessibility
        if state != appModel.permissionState {
            diagnosticsLogger.logTrace("permissions accessibility=\(state.accessibility.rawValue)")
        }
        appModel.permissionState = state
        if hasActivated && accessibilityChanged && rebaselineWindow {
            appWindowMonitor.observeFrontmostApplication(applyRule: false)
        }
        if state.isReadyForManualCorrection {
            if hasActivated && (appModel.monitoringState == .stopped || appModel.monitoringState == .failed),
               lastMonitoringAttempt.map({ ProcessInfo.processInfo.systemUptime - $0 >= monitorRetryInterval }) ?? true {
                startMonitoring()
            } else if hasActivated == false {
                appModel.operatingMode = .ready
            }
        } else {
            if wasReady && hasActivated {
                monitoringGeneration &+= 1
                inputMonitor.stop()
                inputObservationTask?.cancel()
                inputObservationTask = nil
                appModel.monitoringState = .stopped
                lastMonitoringAttempt = nil
                _ = bufferManager.consume(.reset)
                languageSwitchEvidence.reset()
                invalidateCorrectionUndo()
                appModel.pendingLearningCandidate = nil
            }
            appModel.operatingMode = .permissionsRequired
            appModel.statusMessage = state.missingSummary
        }
    }

    private func startObservingPermissionChanges() {
        guard permissionObservationTask == nil else { return }
        permissionObservationTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification
            ) {
                guard let self else { return }
                self.refreshPermissions()
            }
        }
        // A menu-bar app often never becomes active after a grant in System
        // Settings. These checks never prompt or modify system permissions.
        permissionPollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard let self else { return }
                self.refreshPermissions()
            }
        }
        wakeObservationTask = Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                self?.refreshPermissions()
            }
        }
    }

    func refreshFocusDiagnostic() {
        guard let snapshot = resolveContext(includeTreeDiagnostic: true) else {
            appModel.focusedElementDiagnosticSummary = "No focused editable text input."
            appModel.currentContextDescription = "No focused editable text input."
            appModel.statusMessage = BlockedReason.missingFocusedElement.userFacingDescription
            return
        }

        appModel.currentBundleID = snapshot.context.frontmostBundleID
        appModel.currentContextDescription = snapshot.context.summary
        appModel.focusedElementDiagnosticSummary = snapshot.diagnostic.summary
        diagnosticsLogger.logFocusDiagnostic(summary: snapshot.diagnostic.summary)
        appModel.statusMessage = "Focused AX diagnostic refreshed."
    }

    func setAutoFixEnabled(_ enabled: Bool) {
        guard appModel.autoFixEnabled != enabled else {
            return
        }

        appModel.autoFixEnabled = enabled
        invalidateCorrectionUndo()
        appSettingsStore.setAutoFixEnabled(enabled)
        soundFeedbackPlayer.playAutoFixToggleClick()
        appModel.statusMessage = enabled
            ? "Dictionary auto-fix is enabled for writable non-sensitive fields."
            : "Auto-fix is disabled. Manual correction remains available."
    }

    func toggleAutoFix() {
        setAutoFixEnabled(appModel.autoFixEnabled == false)
    }

    func setToggleAutoFixHotkey(_ shortcut: HotkeyShortcut) {
        appModel.toggleAutoFixHotkey = shortcut
        appSettingsStore.setToggleAutoFixHotkey(shortcut)
        hotkeyManager?.updateShortcut(shortcut)
    }

    func refreshLearningCandidate() {
        guard let candidate = appModel.pendingLearningCandidate,
              candidate.isExpired
        else {
            return
        }
        appModel.pendingLearningCandidate = nil
    }

    @discardableResult
    func learnPendingCorrection() -> CorrectionDictionaryEntry? {
        refreshLearningCandidate()
        guard let candidate = appModel.pendingLearningCandidate else {
            return nil
        }

        learnedCorrectionStore.add(candidate.entry)
        appModel.pendingLearningCandidate = nil
        refreshLearnedCorrections()
        appModel.statusMessage = "Learned a local correction."
        return candidate.entry
    }

    func removeLearnedCorrection(id: String) {
        learnedCorrectionStore.remove(id: id)
        refreshLearnedCorrections()
    }

    private func invalidateCorrectionUndo() {
        autoCorrectionUndoTracker.invalidate()
        inputMonitor.invalidateCorrectionUndo()
        undoTargetLayout = nil
    }

    func removeCorrectionException(id: String) {
        correctionExceptionStore.remove(id: id)
        appModel.correctionExceptions = correctionExceptionStore.entries()
    }

    func setLayout(_ layout: KeyboardLayout, participates: Bool) {
        var layouts = appModel.participatingLayouts
        if participates {
            layouts.insert(layout)
        } else {
            guard layouts.count > 2 else {
                appModel.statusMessage = "At least two languages must participate."
                return
            }
            layouts.remove(layout)
        }
        guard layouts.count >= 2 else {
            return
        }
        appModel.participatingLayouts = layouts
        appSettingsStore.setParticipatingLayouts(layouts)
        languageSwitchEvidence.reset()
    }

    func refreshIgnoredApps() {
        appModel.ignoredApps = appPolicyStore.allPolicies()
    }

    func refreshAppLayoutRules() {
        appModel.appLayoutRules = appLayoutRuleStore.rules()
        refreshInputSourceOptions()
    }

    @discardableResult
    func addAppLayoutRule(at url: URL) -> Bool {
        let url = url.resolvingSymlinksInPath()
        guard url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier,
              !AppConstants.applicationBundleIdentifiers.contains(bundleID)
        else {
            appModel.appLayoutRuleMessage = "Choose a macOS application."
            return false
        }
        // Adding the same app again must preserve the user's existing source choice.
        if appLayoutRuleStore.rules().contains(where: { $0.bundleID == bundleID }) { return true }
        let options = inputSourceController.availableSourceOptions()
        guard let source = options.first(where: { $0.keyboardLayout == .usEnglish }) ?? options.first else {
            appModel.appLayoutRuleMessage = "Add an input source in macOS Settings first."
            return false
        }
        let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        appLayoutRuleStore.upsert(AppLayoutRule(bundleID: bundleID, displayName: displayName,
                                               sourceID: source.sourceID, sourceName: source.userFacingName))
        appModel.appLayoutRuleMessage = nil
        refreshAppLayoutRules()
        appWindowMonitor.observeFrontmostApplication(applyRule: false)
        return true
    }

    func setAppLayoutSource(_ sourceID: String, for bundleID: String) {
        guard let source = inputSourceController.availableSourceOptions().first(where: { $0.sourceID == sourceID }),
              var rule = appLayoutRuleStore.rules().first(where: { $0.bundleID == bundleID }) else { return }
        rule.sourceID = source.sourceID
        rule.sourceName = source.userFacingName
        appLayoutRuleStore.upsert(rule)
        appModel.appLayoutRuleMessage = nil
        refreshAppLayoutRules()
    }

    func removeAppLayoutRule(bundleID: String) {
        appLayoutRuleStore.remove(bundleID: bundleID)
        appModel.appLayoutRuleMessage = nil
        refreshAppLayoutRules()
        appWindowMonitor.observeFrontmostApplication(applyRule: false)
    }

    private func handleAppWindowActivation(_ activation: AppWindowActivation, applyRule: Bool) {
        let currentSourceID = inputSourceController.currentSourceIdentifier()
        guard let sourceID = appLayoutActivationPolicy.sourceToSelect(
            bundleID: activation.bundleID, window: activation.window,
            rules: appModel.appLayoutRules, isSensitive: activation.isSensitive, applyRule: applyRule,
            currentSourceID: currentSourceID
        ), sourceID != currentSourceID,
           let window = activation.window, window.isCurrent() else { return }
        invalidateCorrectionUndo()
        _ = bufferManager.consume(.reset)
        languageSwitchEvidence.reset()
        appModel.pendingLearningCandidate = nil
        if inputSourceController.switchToSource(identifier: sourceID) {
            rememberCurrentAppSource()
            inputSourceChanges.observe(inputSourceController.currentSourceIdentifier())
            inputMonitor.refreshKeyboardLayout()
            appModel.appLayoutRuleMessage = nil
        } else {
            if appModel.appLayoutRules.contains(where: { $0.bundleID == activation.bundleID }) {
                appModel.appLayoutRuleMessage = "The configured input source is unavailable or could not be selected. Choose another layout."
            }
        }
    }

    @discardableResult
    func addIgnoredApp(at url: URL) -> Bool {
        let url = url.resolvingSymlinksInPath()
        guard url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier,
              !AppConstants.applicationBundleIdentifiers.contains(bundleID)
        else {
            appModel.statusMessage = "Choose a macOS application."
            return false
        }

        let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        appPolicyStore.upsert(bundleID: bundleID, displayName: displayName, mode: .disabled)
        refreshIgnoredApps()
        appModel.statusMessage = "KeymapShift will not change text in \(displayName)."
        return true
    }

    func removeIgnoredApp(bundleID: String) {
        appPolicyStore.forget(bundleID: bundleID)
        refreshIgnoredApps()
        appModel.statusMessage = "App removed from the ignore list."
    }

    private func installHotkeys() {
        guard hotkeyManager == nil else {
            return
        }

        let manager = HotkeyManager(
            shortcut: appModel.toggleAutoFixHotkey,
            onToggleAutoFix: { [weak self] in
                Task { @MainActor in
                    self?.toggleAutoFix()
                }
            }
        )
        manager.start()
        hotkeyManager = manager
    }

    private func loadPersistedSettings() {
        appModel.autoFixEnabled = appSettingsStore.autoFixEnabled()
        appModel.soundFeedbackEnabled = true
        appSettingsStore.setSoundFeedbackEnabled(true)
        appModel.diagnosticsEnabled = false
        appSettingsStore.setDiagnosticsEnabled(false)
        appModel.toggleAutoFixHotkey = appSettingsStore.toggleAutoFixHotkey()
        appModel.dictionaryCoverageDescription = "\(diagnosticDictionaryStore.count(for: .english).formatted()) English · \(diagnosticDictionaryStore.count(for: .russian).formatted()) Russian · \(diagnosticDictionaryStore.count(for: .ukrainian).formatted()) Ukrainian words"
        refreshIgnoredApps()
        appModel.appLayoutRules = appLayoutRuleStore.rules()
        refreshLearnedCorrections()
        appModel.correctionExceptions = correctionExceptionStore.entries()
    }

    private func refreshInputSourceOptions() {
        let options = inputSourceController.availableSourceOptions()
        appModel.inputSourceOptions = options
        let availableLayouts = KeyboardLayout.allCases.filter { layout in
            options.contains(where: { $0.keyboardLayout == layout })
        }
        appModel.availableLayouts = availableLayouts

        let availableSet = Set(availableLayouts)
        let stored = appSettingsStore.participatingLayouts()
        let participating = (stored ?? availableSet).intersection(availableSet)
        appModel.participatingLayouts = participating.count >= 2 ? participating : availableSet
        appSettingsStore.setParticipatingLayouts(appModel.participatingLayouts)

        for layout in availableLayouts {
            let available = options.filter { $0.keyboardLayout == layout }
            let storedID = appSettingsStore.preferredInputSourceID(for: layout)
            let sourceID = available.first(where: { $0.sourceID == storedID })?.sourceID
                ?? available.first?.sourceID
            if let sourceID {
                appModel.preferredInputSourceIDs[layout] = sourceID
            }
        }
    }

    private func startObservingInputSourceChanges() {
        guard inputSourceObservationTask == nil else { return }
        inputSourceObservationTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: NSTextInputContext.keyboardSelectionDidChangeNotification
            ) {
                guard let self else { return }
                self.handleInputSourceChange()
            }
        }
    }

    private func handleInputSourceChange() {
        rememberCurrentAppSource()
        if let undoTargetLayout, inputSourceController.currentLayout() != undoTargetLayout {
            invalidateCorrectionUndo()
        }
        if inputSourceChanges.observe(inputSourceController.currentSourceIdentifier()) {
            _ = bufferManager.consume(.reset)
            languageSwitchEvidence.reset()
        }
        inputMonitor.refreshKeyboardLayout()
        refreshInputSourceOptions()
        guard let layout = inputSourceController.currentLayout(),
              let sourceID = inputSourceController.currentSourceIdentifier()
        else { return }
        appModel.preferredInputSourceIDs[layout] = sourceID
        appSettingsStore.setPreferredInputSourceID(sourceID, for: layout)
    }

    private func rememberCurrentAppSource() {
        appLayoutActivationPolicy.rememberSource(
            inputSourceController.currentSourceIdentifier(),
            for: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        )
    }

    private func startMonitoring() {
        diagnosticsLogger.logTrace("inputMonitor startRequested")
        monitoringGeneration &+= 1
        let generation = monitoringGeneration
        lastMonitoringAttempt = ProcessInfo.processInfo.systemUptime
        appModel.monitoringState = .starting
        appModel.operatingMode = .starting
        appModel.statusMessage = "Starting keyboard monitoring…"
        inputObservationTask?.cancel()
        inputContinuity = InputEventContinuity(lastSequence: inputMonitor.latestEventSequence())
        let (events, continuation) = MonitoredInputEvent.makeStream()
        inputObservationTask = Task { @MainActor [weak self] in
            for await event in events {
                guard !Task.isCancelled, let self else { return }
                self.consumeMonitoredEvent(event)
            }
        }
        inputMonitor.start(
            eventHandler: { continuation.yield($0) },
            statusHandler: { [weak self] status in
                Task { @MainActor in
                    self?.handleMonitoringStatus(status, generation: generation)
                }
            }
        )
    }

    private func handleMonitoringStatus(_ status: InputMonitorStatus, generation: UInt64) {
        guard generation == monitoringGeneration, appModel.permissionState.isReadyForManualCorrection else { return }
        diagnosticsLogger.logTrace("inputMonitor status=\(status.rawValue)")
        switch status {
        case .eventTapCreated:
            appModel.monitoringState = .active
            appModel.operatingMode = .monitoring
            appModel.statusMessage = "KeymapShift is ready. Auto-fix is available in supported fields."
        case .eventTapCreationFailed:
            // Clear the failed tap thread before a later, rate-limited retry.
            monitoringGeneration &+= 1
            inputMonitor.stop()
            inputObservationTask?.cancel()
            inputObservationTask = nil
            appModel.monitoringState = .failed
            appModel.operatingMode = .blocked
            appModel.statusMessage = "Keyboard monitoring could not start. Check permissions or restart KeymapShift."
        case .firstKeyDownObserved:
            break
        }
    }

    func consumeMonitoredEvent(_ monitoredEvent: MonitoredInputEvent) {
        let event = inputContinuity.consume(monitoredEvent, latestSequence: inputMonitor.latestEventSequence())
        switch event {
        case .navigation, .paste, .reset, .escape:
            invalidateCorrectionUndo()
            appModel.pendingLearningCandidate = nil
            _ = bufferManager.consume(.reset)
            languageSwitchEvidence.reset()
            return
        case .undoCorrection:
            appModel.pendingLearningCandidate = nil
        case .text, .delimiter, .backspace:
            refreshLearningCandidate()
        }

        let focusedSnapshot = resolveContext()
        if let snapshot = focusedSnapshot {
            synchronizeLearningCandidate(with: snapshot.context)
            appModel.currentBundleID = snapshot.context.frontmostBundleID
            appModel.currentContextDescription = snapshot.context.summary
            appModel.focusedElementDiagnosticSummary = snapshot.diagnostic.summary
            guard appPolicyStore.mode(for: snapshot.context.frontmostBundleID) != .disabled else {
                invalidateCorrectionUndo()
                _ = bufferManager.consume(.reset)
                return
            }
        } else {
            appModel.currentContextDescription = "No focused editable text input."
            inputContinuity.discardUntilBoundary()
            invalidateCorrectionUndo()
            appModel.pendingLearningCandidate = nil
            _ = bufferManager.consume(.reset)
            languageSwitchEvidence.reset()
            return
        }

        if let bundleID = focusedSnapshot?.context.frontmostBundleID,
           let candidate = autoCorrectionUndoTracker.take(for: event, bundleID: bundleID) {
            _ = bufferManager.consume(.reset)
            scheduleAutoCorrectionUndo(candidate, inputSequence: monitoredEvent.sequence)
            return
        }
        invalidateCorrectionUndo()

        let outcome = bufferManager.consume(event)

        let completedToken: String
        let trailingDelimiter: String
        if case let .delimiter(delimiter) = event, let token = outcome.completedToken {
            completedToken = token
            trailingDelimiter = String(delimiter)
        } else if let boundary = bufferManager.punctuationBoundary(after: event) {
            completedToken = boundary.token
            trailingDelimiter = boundary.mark
        } else {
            return
        }

        guard let observedLayout = inputSourceController.currentLayout() else {
            diagnosticsLogger.logTrace("autoFixSkipped reason=unsupportedLayout")
            return
        }

        guard ObservedTokenLayoutPolicy.isConsistent(completedToken, with: observedLayout) else {
            diagnosticsLogger.logTrace("autoFixSkipped reason=layoutSnapshotMismatch")
            inputMonitor.refreshKeyboardLayout()
            return
        }

        if (trailingDelimiter == "," || trailingDelimiter == "."),
           correctionExceptionStore.contains(completedToken + trailingDelimiter, layout: observedLayout) {
            return
        }

        let frontmost = NSWorkspace.shared.frontmostApplication
        diagnosticsLogger.logTrace(
            "wordBoundary frontmost=\(frontmost?.bundleIdentifier ?? "unknown") token=\(redactedTokenSummary(completedToken, currentLayout: observedLayout))"
        )
        scheduleAutoFix(
            for: completedToken,
            trailingDelimiter: trailingDelimiter,
            inputSequence: monitoredEvent.sequence,
            observedLayout: observedLayout,
            snapshot: focusedSnapshot
        )
    }

    private func scheduleAutoFix(
        for token: String,
        trailingDelimiter: String,
        inputSequence: UInt64,
        observedLayout: KeyboardLayout,
        snapshot: AXFocusedElementSnapshot?
    ) {
        guard let snapshot else {
            let frontmost = NSWorkspace.shared.frontmostApplication
            diagnosticsLogger.logTrace(
                "autoFixSkipped reason=missingFocusedElement frontmost=\(frontmost?.bundleIdentifier ?? "unknown")"
            )
            return
        }

        let request = CorrectionRequest(
            source: .autoWordBoundary,
            observedToken: token,
            trailingDelimiter: trailingDelimiter,
            selectionMode: .lastWord,
            context: snapshot.context
        )

        let focusIdentity = FocusedInputIdentity.current()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: AppConstants.autoFixDelayNanoseconds)
            self?.perform(
                request: request,
                element: snapshot.element,
                correctionInputSequence: inputSequence,
                observedLayout: observedLayout,
                focusIdentity: focusIdentity
            )
        }
    }

    private func perform(
        request: CorrectionRequest,
        element: AXElementProtocol,
        correctionInputSequence: UInt64,
        observedLayout: KeyboardLayout,
        focusIdentity: FocusedInputIdentity?
    ) {
        guard AutoFixFreshnessPolicy.isFresh(
            scheduledSequence: correctionInputSequence,
            latestSequence: inputMonitor.latestEventSequence()
        ) else {
            diagnosticsLogger.logTrace(
                "autoFixSkipped reason=staleInputSequence bundle=\(request.context.frontmostBundleID)"
            )
            return
        }

        guard appModel.permissionState.isReadyForManualCorrection else {
            let decision: CorrectionDecision = .blocked(.permissionsMissing)
            record(decision: decision, request: request)
            appModel.statusMessage = BlockedReason.permissionsMissing.userFacingDescription
            return
        }

        guard inputSourceController.currentLayout() == observedLayout else {
            let decision: CorrectionDecision = .blocked(.ambiguousEditingState)
            record(decision: decision, request: request)
            diagnosticsLogger.logTrace(
                "autoFixSkipped reason=inputSourceChanged bundle=\(request.context.frontmostBundleID)"
            )
            return
        }
        let currentLayout = observedLayout

        guard appModel.participatingLayouts.contains(currentLayout) else {
            record(decision: .ignore, request: request)
            return
        }

        let proposedDecision = inferenceEngine.inferCorrection(
            for: request.observedToken ?? "",
            currentLayout: currentLayout,
            requiresDictionaryMatch: request.source == .autoWordBoundary
        )

        if proposedDecision == .ignore {
            captureLearningCandidateIfEligible(
                request: request,
                currentLayout: currentLayout
            )
        }
        let participatingDecision = decisionTargetsParticipatingLayout(proposedDecision)
            ? proposedDecision
            : .ignore

        let evaluatedDecision = SafetyGateEvaluator(
            autoFixPolicy: WordBoundaryAutoFixPolicy(
                appPolicyStore: appPolicyStore
            )
        ).evaluate(
            request: adjustedRequestForAutoFix(request),
            proposedDecision: participatingDecision,
            isAutoFixEnabled: appModel.autoFixEnabled
        )

        switch evaluatedDecision {
        case .ignore:
            record(decision: .ignore, request: request)
        case let .blocked(reason):
            record(decision: .blocked(reason), request: request)
            appModel.statusMessage = reason.userFacingDescription
        case let .switchOnly(targetLayout, reason):
            guard inputSourceController.currentLayout() == currentLayout,
                  let focusIdentity,
                  inputMonitor.beginRewrite(expectedSequence: correctionInputSequence, isContextCurrent: {
                      focusIdentity.isCurrent()
                  })
            else { return }
            defer { inputMonitor.finishRewrite() }
            if (currentLayout == .russian || currentLayout == .ukrainian),
               (targetLayout == .russian || targetLayout == .ukrainian),
               languageSwitchEvidence.confirms(target: targetLayout) == false {
                record(decision: .ignore, request: request)
                return
            }
            guard inputMonitor.canContinueRewrite() else { return }
            let didSwitch = switchToLayout(
                targetLayout,
                preferredSourceID: preferredInputSourceID(for: targetLayout)
            )
            record(decision: evaluatedDecision, request: request)
            appModel.statusMessage = didSwitch ? reason : "Could not confirm the keyboard layout switch."
        case let .rewriteAndMaybeSwitch(replacement, targetLayout, reason, _):
            guard inputSourceController.currentLayout() == currentLayout,
                  let focusIdentity,
                  inputMonitor.beginRewrite(expectedSequence: correctionInputSequence, isContextCurrent: {
                      focusIdentity.isCurrent()
                  })
            else {
                diagnosticsLogger.logTrace("autoFixSkipped reason=staleInputOrFocus")
                return
            }
            defer { inputMonitor.finishRewrite() }
            let originalDelimiter = request.trailingDelimiter ?? ""
            let delimiter = RewriteDelimiter(
                original: originalDelimiter,
                replacement: layoutMapper.mapTrailingPunctuation(originalDelimiter, from: currentLayout, to: targetLayout)
            )
            if AXRewriteRoutingPolicy.requiresBoundedFallback(
                bundleID: request.context.frontmostBundleID,
                controlKind: request.context.controlKind,
                accessibilityRole: element.role
            ) {
                diagnosticsLogger.logTrace(
                    "rewriteRouting path=boundedFallback bundle=\(request.context.frontmostBundleID) role=\(element.role ?? "unknown")"
                )
                if performSyntheticFallbackIfAllowed(
                    error: AXElementError.unsupported,
                    request: request,
                    delimiter: delimiter,
                    replacement: replacement,
                    targetLayout: targetLayout,
                    sourceLayout: currentLayout,
                    correctionInputSequence: correctionInputSequence,
                    evaluatedDecision: evaluatedDecision,
                    reason: reason,
                    focusIdentity: focusIdentity
                ) {
                    return
                }

                let failedDecision: CorrectionDecision = .blocked(.rewriteFailed)
                record(decision: failedDecision, request: request)
                appModel.statusMessage = BlockedReason.rewriteFailed.userFacingDescription
                return
            }

            do {
                diagnosticsLogger.logTrace(
                    "rewriteState \(AXRewriteEngine.redactedLastWordRewriteState(in: element, observedToken: request.observedToken))"
                )
                guard inputMonitor.canContinueRewrite() else { return }
                switch request.selectionMode {
                case .selectedText:
                    try rewriteEngine.replaceSelectedText(in: element, replacement: replacement)
                case .lastWord, .none:
                    try rewriteEngine.replaceLastWordAtCaret(
                        in: element,
                        replacement: replacement,
                        observedToken: request.observedToken,
                        delimiter: delimiter,
                        strategy: axRewriteStrategy(
                            for: request.context.controlKind,
                            element: element
                        )
                    )
                }
                _ = bufferManager.consume(.reset)
                guard inputMonitor.canContinueRewrite() else { return }
                let didSwitch = switchToLayout(
                    targetLayout,
                    preferredSourceID: preferredInputSourceID(for: targetLayout)
                )
                recordUndoCandidate(
                    request: request,
                    delimiter: delimiter,
                    replacement: replacement,
                    sourceLayout: currentLayout,
                    targetLayout: targetLayout,
                    correctionInputSequence: correctionInputSequence,
                    focusIdentity: focusIdentity
                )
                record(decision: evaluatedDecision, request: request)
                playCorrectionSoundIfEnabled()
                appModel.statusMessage = didSwitch
                    ? reason
                    : "Text was corrected, but the keyboard layout switch was not confirmed."
            } catch {
                if performSyntheticFallbackIfAllowed(
                    error: error,
                    request: request,
                    delimiter: delimiter,
                    replacement: replacement,
                    targetLayout: targetLayout,
                    sourceLayout: currentLayout,
                    correctionInputSequence: correctionInputSequence,
                    evaluatedDecision: evaluatedDecision,
                    reason: reason,
                    focusIdentity: focusIdentity
                ) {
                    return
                }

                let failedDecision: CorrectionDecision = .blocked(.rewriteFailed)
                let errorSummary: String
                if let axError = error as? AXElementError {
                    errorSummary = axError.userFacingDescription
                } else {
                    errorSummary = String(describing: type(of: error))
                }
                diagnosticsLogger.logTrace("rewriteError \(errorSummary)")
                record(decision: failedDecision, request: request)
                if let axError = error as? AXElementError {
                    appModel.statusMessage = "\(BlockedReason.rewriteFailed.userFacingDescription) \(axError.userFacingDescription)"
                } else {
                    appModel.statusMessage = BlockedReason.rewriteFailed.userFacingDescription
                }
            }
        }
    }

    private func adjustedRequestForAutoFix(_ request: CorrectionRequest) -> CorrectionRequest {
        guard request.source == .autoWordBoundary else {
            return request
        }

        return CorrectionRequest(
            source: request.source,
            observedToken: request.observedToken,
            trailingDelimiter: request.trailingDelimiter,
            selectionMode: request.selectionMode,
            context: request.context
        )
    }

    private func performSyntheticFallbackIfAllowed(
        error: Error,
        request: CorrectionRequest,
        delimiter: RewriteDelimiter,
        replacement: String,
        targetLayout: KeyboardLayout,
        sourceLayout: KeyboardLayout,
        correctionInputSequence: UInt64,
        evaluatedDecision: CorrectionDecision,
        reason: String,
        focusIdentity: FocusedInputIdentity?
    ) -> Bool {
        guard inputMonitor.canContinueRewrite(),
              request.source == .autoWordBoundary,
              request.selectionMode == .lastWord,
              syntheticFallbackAllowed(for: request.context.frontmostBundleID),
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == request.context.frontmostBundleID,
              SyntheticTextFallbackRewriteEngine.canRecover(after: error),
              let observedToken = request.observedToken,
              request.trailingDelimiter != nil
        else {
            return false
        }

        guard switchToLayout(
            targetLayout,
            preferredSourceID: preferredInputSourceID(for: targetLayout)
        ) else {
            diagnosticsLogger.logTrace("syntheticFallback result=sourceSwitchFailed bundle=\(request.context.frontmostBundleID)")
            return false
        }

        let modifierFlags = CGEventSource.flagsState(.combinedSessionState)
        diagnosticsLogger.logTrace(
            "syntheticFallback case input{\(RedactedTextCaseSummary.describe(observedToken))} replacement{\(RedactedTextCaseSummary.describe(replacement))} shift=\(modifierFlags.contains(.maskShift)) capsLock=\(modifierFlags.contains(.maskAlphaShift))"
        )
        guard syntheticFallbackRewriteEngine.replaceLastToken(
            observedToken: observedToken,
            replacement: replacement,
            delimiter: delimiter,
            targetLayout: targetLayout,
            canContinue: { [inputMonitor] in inputMonitor.canContinueRewrite() }
        ) else {
            diagnosticsLogger.logTrace("syntheticFallback result=refused bundle=\(request.context.frontmostBundleID)")
            return false
        }

        _ = bufferManager.consume(.reset)
        diagnosticsLogger.logTrace("syntheticFallback result=success bundle=\(request.context.frontmostBundleID)")
        recordUndoCandidate(
            request: request,
            delimiter: delimiter,
            replacement: replacement,
            sourceLayout: sourceLayout,
            targetLayout: targetLayout,
            correctionInputSequence: correctionInputSequence,
            focusIdentity: focusIdentity
        )
        record(decision: evaluatedDecision, request: request)
        appModel.statusMessage = reason
        return true
    }

    private func recordUndoCandidate(
        request: CorrectionRequest,
        delimiter: RewriteDelimiter,
        replacement: String,
        sourceLayout: KeyboardLayout,
        targetLayout: KeyboardLayout,
        correctionInputSequence: UInt64,
        focusIdentity: FocusedInputIdentity?
    ) {
        guard request.source == .autoWordBoundary,
              AutoFixFreshnessPolicy.isFresh(
                  scheduledSequence: correctionInputSequence,
                  latestSequence: inputMonitor.latestEventSequence()
              ),
              let originalToken = request.observedToken,
              originalToken.isEmpty == false,
              originalToken != replacement,
              let focusIdentity, focusIdentity.isCurrent()
        else {
            diagnosticsLogger.logTrace("correctionUndo candidate=unavailable")
            return
        }

        let expiresAt = Date().addingTimeInterval(AppConstants.autoCorrectionUndoLifetime)
        autoCorrectionUndoTracker.record(
            AutoCorrectionUndoCandidate(
                originalToken: originalToken,
                replacementToken: replacement,
                sourceLayout: sourceLayout,
                targetLayout: targetLayout,
                bundleID: request.context.frontmostBundleID,
                expiresAt: expiresAt,
                delimiter: delimiter,
                focusIdentity: focusIdentity
            )
        )
        undoTargetLayout = targetLayout
        guard inputMonitor.armCorrectionUndo(
            expiresAt: expiresAt, expectedSequence: correctionInputSequence,
            contextIsCurrent: { focusIdentity.isCurrent() }
        ) else {
            invalidateCorrectionUndo()
            diagnosticsLogger.logTrace("correctionUndo candidate=stale")
            return
        }
        diagnosticsLogger.logTrace("correctionUndo candidate=armed")
    }

    private func scheduleAutoCorrectionUndo(_ candidate: AutoCorrectionUndoCandidate, inputSequence: UInt64) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: AppConstants.autoCorrectionUndoDelayNanoseconds)
            self?.performAutoCorrectionUndo(candidate, inputSequence: inputSequence)
        }
    }

    func performAutoCorrectionUndo(_ candidate: AutoCorrectionUndoCandidate, inputSequence: UInt64) {
        guard inputMonitor.latestEventSequence() == inputSequence,
              candidate.expiresAt > Date(),
              candidate.focusIdentity?.isCurrent() == true,
              inputSourceController.currentLayout() == candidate.targetLayout,
              appModel.permissionState.isReadyForManualCorrection,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == candidate.bundleID,
              appPolicyStore.mode(for: candidate.bundleID) != .disabled,
              let snapshot = resolveContext(),
              snapshot.context.frontmostBundleID == candidate.bundleID,
              snapshot.context.isSecureInput == false,
              snapshot.context.isPasswordLike == false,
              snapshot.context.isTerminalLike == false,
              snapshot.context.supportsWritableAXText,
              snapshot.context.supportsSelectionRange
        else {
            diagnosticsLogger.logTrace("correctionUndo result=refused bundle=\(candidate.bundleID)")
            return
        }

        guard let focusIdentity = candidate.focusIdentity,
              inputMonitor.beginRewrite(expectedSequence: inputSequence, isContextCurrent: {
                  focusIdentity.isCurrent()
              })
        else { return }
        defer { inputMonitor.finishRewrite() }

        do {
            if AXRewriteRoutingPolicy.requiresBoundedFallback(
                bundleID: candidate.bundleID, controlKind: snapshot.context.controlKind,
                accessibilityRole: snapshot.element.role
            ) { throw AXElementError.unsupported }
            guard inputMonitor.canContinueRewrite() else { return }
            try rewriteEngine.replaceLastWordAtCaret(
                in: snapshot.element,
                replacement: candidate.originalToken,
                observedToken: candidate.replacementToken,
                delimiter: candidate.delimiter.reversed,
                strategy: axRewriteStrategy(
                    for: snapshot.context.controlKind,
                    element: snapshot.element
                )
            )
            guard inputMonitor.canContinueRewrite() else { return }
            let restoredLayout = switchToLayout(
                candidate.sourceLayout,
                preferredSourceID: preferredInputSourceID(for: candidate.sourceLayout)
            )
            completeAutoCorrectionUndo(candidate, path: "ax")
            if restoredLayout == false {
                appModel.statusMessage = "Word restored, but the original keyboard layout could not be confirmed."
            }
        } catch {
            guard inputMonitor.canContinueRewrite(),
                  syntheticFallbackAllowed(for: candidate.bundleID),
                  SyntheticTextFallbackRewriteEngine.canRecover(after: error),
                  switchToLayout(
                    candidate.sourceLayout,
                    preferredSourceID: preferredInputSourceID(for: candidate.sourceLayout)
                  )
            else {
                diagnosticsLogger.logTrace("correctionUndo result=failed bundle=\(candidate.bundleID)")
                return
            }
            guard syntheticFallbackRewriteEngine.replaceLastToken(
                    observedToken: candidate.replacementToken,
                    replacement: candidate.originalToken,
                    delimiter: candidate.delimiter.reversed,
                    targetLayout: candidate.sourceLayout,
                    canContinue: { [inputMonitor] in inputMonitor.canContinueRewrite() }
                  )
            else {
                diagnosticsLogger.logTrace("correctionUndo result=failed bundle=\(candidate.bundleID)")
                return
            }
            completeAutoCorrectionUndo(candidate, path: "fallback")
        }
    }

    func completeAutoCorrectionUndo(_ candidate: AutoCorrectionUndoCandidate, path: String) {
        diagnosticsLogger.logTrace("correctionUndo result=success path=\(path) bundle=\(candidate.bundleID)")
        invalidateCorrectionUndo()
        let entry = CorrectionException(token: candidate.originalToken, layout: candidate.sourceLayout)
        correctionExceptionStore.add(entry)
        appModel.correctionExceptions = correctionExceptionStore.entries()
        appModel.statusMessage = appModel.correctionExceptions.contains(entry)
            ? "Correction undone. Saved an exception for this layout and letter case."
            : "Correction undone, but the exception could not be saved."
    }

    private func syntheticFallbackAllowed(for bundleID: String) -> Bool {
        return appPolicyStore.mode(for: bundleID).allowsSyntheticFallback
    }

    @discardableResult
    private func switchToLayout(_ layout: KeyboardLayout, preferredSourceID: String?) -> Bool {
        let didSwitch = inputSourceController.switchToLayout(
            layout,
            preferredSourceID: preferredSourceID
        )
        if didSwitch {
            rememberCurrentAppSource()
            if inputSourceChanges.observe(inputSourceController.currentSourceIdentifier()) {
                _ = bufferManager.consume(.reset)
                languageSwitchEvidence.reset()
            }
            inputMonitor.refreshKeyboardLayout()
        }
        return didSwitch
    }

    private func axRewriteStrategy(
        for controlKind: AppContext.ControlKind,
        element: AXElementProtocol
    ) -> AXLastWordRewriteStrategy {
        switch controlKind {
        case .browserTextInput, .browserTextArea, .browserContentEditable:
            .selectedTextOnly
        case .nativeTextInput where element.isSelectedTextSettable:
            .selectedTextOnly
        case .nativeTextInput, .terminal, .secureTextField, .unknown:
            .valueReplacement
        }
    }

    private func resolveContext(includeTreeDiagnostic: Bool = false) -> AXFocusedElementSnapshot? {
        guard let snapshot = focusedElementResolver.resolveFocusedElement(
            includeTreeDiagnostic: includeTreeDiagnostic
        ) else {
            return nil
        }
        appModel.focusedElementDiagnosticSummary = snapshot.diagnostic.summary

        return snapshot
    }

    private func captureLearningCandidateIfEligible(
        request: CorrectionRequest,
        currentLayout: KeyboardLayout
    ) {
        let context = request.context
        guard request.source == .autoWordBoundary,
              appModel.autoFixEnabled,
              context.isSecureInput == false,
              context.isPasswordLike == false,
              context.isTerminalLike == false,
              context.supportsWritableAXText,
              context.supportsSelectionRange,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == context.frontmostBundleID,
              let token = request.observedToken,
              let entry = inferenceEngine.learningCandidate(for: token, currentLayout: currentLayout),
              learningCandidatePresentationPolicy.shouldPresent(entry)
        else {
            return
        }

        appModel.pendingLearningCandidate = PendingLearningCandidate(
            entry: entry,
            frontmostBundleID: context.frontmostBundleID,
            expiresAt: Date().addingTimeInterval(AppConstants.learningCandidateLifetime)
        )
    }

    private func synchronizeLearningCandidate(with context: AppContext) {
        guard let candidate = appModel.pendingLearningCandidate else {
            return
        }

        if candidate.isExpired
            || candidate.frontmostBundleID != context.frontmostBundleID
            || context.isSecureInput
            || context.isPasswordLike
            || context.isTerminalLike {
            appModel.pendingLearningCandidate = nil
        }
    }

    private func refreshLearnedCorrections() {
        appModel.learnedCorrections = learnedCorrectionStore.entries()
    }

    private func preferredInputSourceID(for layout: KeyboardLayout) -> String {
        appModel.preferredInputSourceIDs[layout]
            ?? inputSourceController.availableSourceOptions().first(where: { $0.keyboardLayout == layout })?.sourceID
            ?? {
                switch layout {
                case .usEnglish: AppConstants.usEnglishSourceID
                case .russian: AppConstants.russianSourceID
                case .ukrainian: AppConstants.ukrainianSourceID
                }
            }()
    }

    private func decisionTargetsParticipatingLayout(_ decision: CorrectionDecision) -> Bool {
        switch decision {
        case let .switchOnly(targetLayout, _):
            appModel.participatingLayouts.contains(targetLayout)
        case let .rewriteAndMaybeSwitch(_, targetLayout, _, _):
            appModel.participatingLayouts.contains(targetLayout)
        case .ignore, .blocked:
            true
        }
    }

    private func redactedTokenSummary(_ token: String, currentLayout: KeyboardLayout?) -> String {
        let latinCount = token.unicodeScalars.filter {
            CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ").contains($0)
        }.count
        let russianCount = token.unicodeScalars.filter {
            CharacterSet(charactersIn: "абвгдеёжзийклмнопрстуфхцчшщъыьэюяАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ").contains($0)
        }.count
        let dictionaryHit = diagnosticDictionaryStore.lookup(token, currentLayout: currentLayout) != nil
        return "length=\(token.count) latin=\(latinCount) russian=\(russianCount) \(RedactedTextCaseSummary.describe(token)) dictionaryHit=\(dictionaryHit)"
    }

    private func record(decision: CorrectionDecision, request: CorrectionRequest) {
        diagnosticsLogger.log(
            decision: decision,
            request: request,
            focusedAXSummary: appModel.focusedElementDiagnosticSummary
        )
        appModel.updateDiagnostics(diagnosticsLogger.events)
    }

    private func playCorrectionSoundIfEnabled() {
        guard CorrectionFeedbackPolicy.shouldPlaySuccessSound(
            didRewriteText: true,
            soundFeedbackEnabled: appModel.soundFeedbackEnabled
        ) else {
            return
        }

        soundFeedbackPlayer.playCorrectionSuccess()
    }
}
