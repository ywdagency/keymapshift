import Foundation

/// If events are lost, no suffix of the interrupted word is eligible for rewriting.
struct InputEventContinuity {
    private var lastSequence: UInt64
    private var discardingPartialToken = false

    init(lastSequence: UInt64) {
        self.lastSequence = lastSequence
    }

    mutating func discardAfterFailedInspection(of event: NormalizedInputEvent) {
        // A failed delimiter discards the completed word. The next word starts fresh.
        if case .delimiter = event {
            discardingPartialToken = false
        } else {
            discardingPartialToken = true
        }
    }

    mutating func consume(_ monitoredEvent: MonitoredInputEvent, latestSequence: UInt64? = nil) -> NormalizedInputEvent {
        let isBacklogged = latestSequence.map {
            $0 > monitoredEvent.sequence && $0 - monitoredEvent.sequence > 8
        } ?? false
        if monitoredEvent.sequence != lastSequence &+ 1 || isBacklogged {
            discardingPartialToken = true
        }
        lastSequence = monitoredEvent.sequence
        guard discardingPartialToken else { return monitoredEvent.event }
        if case .delimiter = monitoredEvent.event {
            discardingPartialToken = false
        }
        return .reset
    }
}

extension MonitoredInputEvent {
    static func makeStream() -> (AsyncStream<Self>, AsyncStream<Self>.Continuation) {
        AsyncStream<Self>.makeStream(bufferingPolicy: .bufferingNewest(128))
    }
}
