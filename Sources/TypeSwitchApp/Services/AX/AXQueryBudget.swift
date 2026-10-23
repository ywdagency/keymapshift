import ApplicationServices
import Foundation

/// A shared deadline for one inspection, including all of its diagnostic reads.
/// A timeout invalidates the whole snapshot; partial safety metadata is never reused.
final class AXQueryBudget {
    static let messagingTimeout: Float = 0.02
    private let now: () -> TimeInterval
    private let deadline: TimeInterval
    private var failed = false

    init(duration: TimeInterval = 0.04, now: @escaping () -> TimeInterval = {
        ProcessInfo.processInfo.systemUptime
    }) {
        self.now = now
        deadline = now() + duration
    }

    var isValid: Bool { !failed && now() < deadline }

    func perform(
        setTimeout: (Float) -> AXError,
        operation: () -> AXError
    ) -> AXError {
        guard isValid else { return .cannotComplete }
        let remaining = deadline - now()
        guard remaining > 0 else { return .cannotComplete }
        let timeout = min(Self.messagingTimeout, Float(remaining))
        guard setTimeout(timeout) == .success else {
            failed = true
            return .cannotComplete
        }
        let result = operation()
        switch result {
        case .success, .attributeUnsupported, .noValue:
            break
        default:
            failed = true
        }
        return isValid ? result : .cannotComplete
    }
}

struct AXResolutionBackoff {
    private var retryAfter: [pid_t: TimeInterval] = [:]

    func allows(_ pid: pid_t, now: TimeInterval) -> Bool {
        now >= (retryAfter[pid] ?? 0)
    }

    mutating func recordFailure(_ pid: pid_t, now: TimeInterval) {
        retryAfter = retryAfter.filter { $0.value > now }
        retryAfter[pid] = now + 0.5
    }
}
