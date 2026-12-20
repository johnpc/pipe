import Testing
import AVFoundation
@testable import pipe

struct StallWatchdogPolicyTests {
    @Test func aPlayingEngineIsNeverReloaded() {
        #expect(StallWatchdogPolicy.verdict(silentFor: 1_000, engine: .playing) == .wait)
    }

    @Test func aBufferingEngineIsBelievedUntilTheBudget() {
        // A cold stream or a 10-hour file can take well over five seconds.
        #expect(StallWatchdogPolicy.verdict(silentFor: 5, engine: .buffering) == .wait)
        #expect(StallWatchdogPolicy.verdict(silentFor: StallWatchdogPolicy.budget - 1, engine: .buffering) == .wait)
        #expect(StallWatchdogPolicy.verdict(silentFor: StallWatchdogPolicy.budget, engine: .buffering) == .reload)
    }

    @Test func anIdleEngineGetsOnlyTheShortGrace() {
        #expect(StallWatchdogPolicy.verdict(silentFor: StallWatchdogPolicy.idleGrace - 1, engine: .idle) == .wait)
        #expect(StallWatchdogPolicy.verdict(silentFor: StallWatchdogPolicy.idleGrace, engine: .idle) == .reload)
    }

    @Test func budgetIsGenerous() {
        #expect(StallWatchdogPolicy.budget >= 20)
        #expect(StallWatchdogPolicy.idleGrace < StallWatchdogPolicy.budget)
    }

    @Test func engineStateReadsWaitingReasons() {
        #expect(EngineState(status: .playing, reason: nil) == .playing)
        #expect(EngineState(status: .waitingToPlayAtSpecifiedRate, reason: .toMinimizeStalls) == .buffering)
        #expect(EngineState(status: .waitingToPlayAtSpecifiedRate, reason: .evaluatingBufferingRate) == .buffering)
        #expect(EngineState(status: .waitingToPlayAtSpecifiedRate, reason: .noItemToPlay) == .idle)
        #expect(EngineState(status: .waitingToPlayAtSpecifiedRate, reason: nil) == .idle)
        #expect(EngineState(status: .paused, reason: nil) == .idle)
    }

    @Test func engineLabelsAreDistinct() {
        #expect(Set([EngineState.playing, .buffering, .idle].map(\.label)).count == 3)
    }

    @Test func observationReadsAFreshPlayerAsIdleWithNoBuffer() {
        // A player with no item has nothing loaded and is paused: idle, zero buffered.
        let observed = StallObservation.read(AVPlayer(), position: 7)
        #expect(observed.progress == StallProgress(position: 7, bufferedEnd: 0))
        #expect(observed.engine == .idle)
    }
}
