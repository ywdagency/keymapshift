import AppKit
import ApplicationServices
import Carbon

struct AppWindowIdentity: Equatable {
    let processID: pid_t
    let window: AXUIElement

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.processID == rhs.processID && CFEqual(lhs.window, rhs.window)
    }

    @MainActor
    func isCurrent() -> Bool {
        guard !IsSecureEventInputEnabled(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == processID,
              let current = AppWindowActivationMonitor.focusedWindow(processID: processID)
        else { return false }
        return CFEqual(window, current)
    }
}

struct AppWindowActivation {
    let bundleID: String?
    let window: AppWindowIdentity?
    let isSensitive: Bool
}

/// Watches only window identity and control role metadata in a configured or
/// remembered frontmost app. Untracked apps emit only their bundle identity.
/// There is no launch observer, polling, window-title access, or text collection.
@MainActor
final class AppWindowActivationMonitor {
    var shouldObserve: (String) -> Bool = { _ in false }
    var onFocus: (AppWindowActivation, Bool) -> Void = { _, _ in }
    private var observation: WindowObservation?
    private var backoff = AXResolutionBackoff()

    func observeFrontmostApplication(applyRule: Bool = true) {
        observation = nil
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier
        else {
            onFocus(AppWindowActivation(bundleID: nil, window: nil, isSensitive: false), applyRule)
            return
        }
        guard shouldObserve(bundleID), AXIsProcessTrusted() else {
            onFocus(AppWindowActivation(bundleID: bundleID, window: nil, isSensitive: false), applyRule)
            return
        }

        var observer: AXObserver?
        let result = AXObserverCreate(app.processIdentifier, { _, _, _, refcon in
            guard let refcon else { return }
            // The observer source is installed exclusively on the main run loop.
            MainActor.assumeIsolated {
                Unmanaged<AppWindowActivationMonitor>.fromOpaque(refcon).takeUnretainedValue().emitFocus()
            }
        }, &observer)
        if result == .success, let observer {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, AXQueryBudget.messagingTimeout)
            for notification in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
                                 kAXWindowCreatedNotification, kAXWindowMiniaturizedNotification,
                                 kAXWindowDeminiaturizedNotification, kAXUIElementDestroyedNotification] {
                _ = AXObserverAddNotification(observer, element, notification as CFString,
                                              Unmanaged.passUnretained(self).toOpaque())
            }
            observation = WindowObservation(observer: observer, processID: app.processIdentifier)
        }
        emitFocus(applyRule: applyRule)
    }

    private func emitFocus(applyRule: Bool = true) {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier,
              shouldObserve(bundleID), AXIsProcessTrusted(),
              backoff.allows(app.processIdentifier, now: ProcessInfo.processInfo.systemUptime),
              observation == nil || observation?.processID == app.processIdentifier
        else { return }
        let budget = AXQueryBudget()
        let window = Self.focusedWindow(processID: app.processIdentifier, budget: budget).map {
            AppWindowIdentity(processID: app.processIdentifier, window: $0)
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        let focused = Self.elementAttribute(element, kAXFocusedUIElementAttribute, budget: budget)
        let roles = focused.map { [Self.stringAttribute($0, kAXRoleAttribute, budget: budget),
                                   Self.stringAttribute($0, kAXSubroleAttribute, budget: budget)] } ?? []
        let passwordLike = roles.compactMap { $0?.lowercased() }.contains {
            $0.contains("secure") || $0.contains("password")
        }
        let terminalLike = ["com.apple.Terminal", "com.googlecode.iterm2"].contains(bundleID)
        if !budget.isValid {
            backoff.recordFailure(app.processIdentifier, now: ProcessInfo.processInfo.systemUptime)
        }
        onFocus(AppWindowActivation(bundleID: bundleID, window: window,
                                    isSensitive: !budget.isValid || focused == nil
                                        || IsSecureEventInputEnabled() || passwordLike || terminalLike), applyRule)
    }

    static func focusedWindow(processID: pid_t, budget: AXQueryBudget = AXQueryBudget()) -> AXUIElement? {
        let element = AXUIElementCreateApplication(processID)
        guard let window = elementAttribute(element, kAXFocusedWindowAttribute, budget: budget),
              stringAttribute(window, kAXRoleAttribute, budget: budget) == kAXWindowRole
        else { return nil }
        if let minimized = attribute(window, kAXMinimizedAttribute, budget: budget),
           CFGetTypeID(minimized) == CFBooleanGetTypeID(),
           CFBooleanGetValue((minimized as! CFBoolean)) { return nil }
        return budget.isValid ? window : nil
    }

    private static func elementAttribute(_ element: AXUIElement, _ name: String, budget: AXQueryBudget) -> AXUIElement? {
        guard let value = attribute(element, name, budget: budget),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func stringAttribute(_ element: AXUIElement, _ name: String, budget: AXQueryBudget) -> String? {
        attribute(element, name, budget: budget) as? String
    }

    private static func attribute(_ element: AXUIElement, _ name: String, budget: AXQueryBudget) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = budget.perform(setTimeout: { AXUIElementSetMessagingTimeout(element, $0) }) {
            AXUIElementCopyAttributeValue(element, name as CFString, &value)
        }
        return result == .success ? value : nil
    }
}

private final class WindowObservation: @unchecked Sendable {
    let observer: AXObserver
    let processID: pid_t

    init(observer: AXObserver, processID: pid_t) {
        self.observer = observer
        self.processID = processID
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    deinit {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
