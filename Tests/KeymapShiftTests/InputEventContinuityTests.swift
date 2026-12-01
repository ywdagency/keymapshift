import Testing
@testable import KeymapShiftApp

@Test
func inputSequenceGapDiscardsTheWholeInterruptedWord() {
    var continuity = InputEventContinuity(lastSequence: 0)
    var buffer = BufferManager()
    _ = buffer.consume(continuity.consume(.init(sequence: 1, event: .text("g"))))
    #expect(continuity.consume(.init(sequence: 3, event: .text("h"))) == .reset)
    _ = buffer.consume(.reset)
    #expect(continuity.consume(.init(sequence: 4, event: .backspace)) == .reset)
    #expect(continuity.consume(.init(sequence: 5, event: .reset)) == .reset)
    #expect(continuity.consume(.init(sequence: 6, event: .text("i"))) == .reset)
    #expect(continuity.consume(.init(sequence: 7, event: .delimiter(" "))) == .reset)
    _ = buffer.consume(continuity.consume(.init(sequence: 8, event: .text("a"))))
    let outcome = buffer.consume(continuity.consume(.init(sequence: 9, event: .delimiter(" "))))
    #expect(outcome.completedToken == "a")
}

@Test
func failedContextInspectionCannotTurnTheNextSuffixIntoAWord() {
    var continuity = InputEventContinuity(lastSequence: 0)
    continuity.discardAfterFailedInspection(of: .text("x"))
    #expect(continuity.consume(.init(sequence: 1, event: .text("a"))) == .reset)
    #expect(continuity.consume(.init(sequence: 2, event: .undoCorrection)) == .reset)
    #expect(continuity.consume(.init(sequence: 3, event: .delimiter(" "))) == .reset)
    #expect(continuity.consume(.init(sequence: 4, event: .text("b"))) == .text("b"))
}

@Test
func failedDelimiterInspectionDoesNotDiscardTheFollowingWord() {
    var continuity = InputEventContinuity(lastSequence: 0)
    continuity.discardAfterFailedInspection(of: .delimiter(" "))
    #expect(continuity.consume(.init(sequence: 1, event: .text("g"))) == .text("g"))
}

@Test
func inputBacklogIsDiscardedBeforePerformingSlowContextInspections() {
    var continuity = InputEventContinuity(lastSequence: 0)
    #expect(continuity.consume(.init(sequence: 1, event: .text("a")), latestSequence: 12) == .reset)
    #expect(continuity.consume(.init(sequence: 2, event: .delimiter(" ")), latestSequence: 12) == .reset)
    #expect(continuity.consume(.init(sequence: 3, event: .text("b")), latestSequence: 12) == .reset)
    #expect(continuity.consume(.init(sequence: 4, event: .text("c")), latestSequence: 12) == .reset)
    #expect(continuity.consume(.init(sequence: 5, event: .delimiter(" ")), latestSequence: 12) == .reset)
    #expect(continuity.consume(.init(sequence: 6, event: .text("d")), latestSequence: 12) == .text("d"))
}

private final class UnavailableFocusResolver: FocusedElementResolving {
    var calls = 0
    func resolveFocusedElement(includeTreeDiagnostic: Bool) -> AXFocusedElementSnapshot? {
        calls += 1
        return nil
    }
}

@Test @MainActor
func coordinatorSkipsAxForResetsAndForTheRestOfAnUninspectedWord() {
    let resolver = UnavailableFocusResolver()
    let coordinator = LayoutCoordinator(appModel: AppModel(), focusedElementResolver: resolver)
    coordinator.consumeMonitoredEvent(.init(sequence: 1, event: .reset))
    coordinator.consumeMonitoredEvent(.init(sequence: 2, event: .navigation))
    coordinator.consumeMonitoredEvent(.init(sequence: 3, event: .text("a")))
    #expect(resolver.calls == 1)
    coordinator.consumeMonitoredEvent(.init(sequence: 4, event: .text("b")))
    coordinator.consumeMonitoredEvent(.init(sequence: 5, event: .delimiter(" ")))
    #expect(resolver.calls == 1)
    coordinator.consumeMonitoredEvent(.init(sequence: 6, event: .text("c")))
    #expect(resolver.calls == 2)
}

@Test
func boundedInputStreamDropsOldEventsAndResynchronizesAtBoundary() async {
    let (stream, continuation) = MonitoredInputEvent.makeStream()
    for sequence in 1...256 {
        continuation.yield(.init(sequence: UInt64(sequence), event: .text("a")))
    }
    continuation.finish()
    var received = 0
    var continuity = InputEventContinuity(lastSequence: 0)
    for await event in stream {
        received += 1
        #expect(continuity.consume(event) == .reset)
    }
    #expect(received == 128)
    #expect(continuity.consume(.init(sequence: 257, event: .delimiter(" "))) == .reset)
    #expect(continuity.consume(.init(sequence: 258, event: .text("b"))) == .text("b"))
}
