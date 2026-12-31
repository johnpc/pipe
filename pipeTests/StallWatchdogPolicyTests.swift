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

    @Test func aRefusedURLIsReloadedAtOnce() {
        // The error log says the server refused the stream: the budget would
        // only spend background time the reload needs.
        #expect(StallWatchdogPolicy.verdict(silentFor: 0, engine: .buffering, urlDead: true) == .reload)
        #expect(StallWatchdogPolicy.verdict(silentFor: 0, engine: .idle, urlDead: true) == .reload)
        #expect(StallWatchdogPolicy.verdict(silentFor: 0, engine: .playing, urlDead: true) == .wait)
    }

    @Test func deadURLReadsTheNewestErrorAgainstTheWait() {
        let since = Date(timeIntervalSince1970: 1_000)
        #expect(StallObservation.isDeadURL(status: 403, at: since.addingTimeInterval(1), since: since))
        #expect(StallObservation.isDeadURL(status: 404, at: since.addingTimeInterval(-5), since: since))  // just before: caused it
        #expect(!StallObservation.isDeadURL(status: 403, at: since.addingTimeInterval(-60), since: since)) // an old, recovered error
        #expect(!StallObservation.isDeadURL(status: 500, at: since, since: since))  // the server's moment, not the URL's
        #expect(!StallObservation.isDeadURL(status: 0, at: since, since: since))
        #expect(!StallObservation.isDeadURL(status: nil, at: nil, since: since))
        #expect(StallObservation.isDeadURL(status: 410, at: nil, since: nil))      // no clock to judge by: believe it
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

    @Test func bufferedEndIsTheFurthestFiniteRange() {
        let range = { (start: Double, length: Double) in
            NSValue(timeRange: CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600)))
        }
        #expect(StallObservation.bufferedEnd([]) == 0)
        #expect(StallObservation.bufferedEnd([range(0, 10), range(30, 12)]) == 42)
        let open = NSValue(timeRange: CMTimeRange(start: .zero, duration: .indefinite))
        #expect(StallObservation.bufferedEnd([open, range(0, 5)]) == 5)  // an indefinite range is ignored
    }

    @Test func observationReadsAFreshPlayerAsIdleWithNoBuffer() {
        // A player with no item has nothing loaded and is paused: idle, zero buffered.
        let observed = StallObservation.read(AVPlayer(), position: 7)
        #expect(observed.progress == StallProgress(position: 7, bufferedEnd: 0))
        #expect(observed.engine == .idle)
        #expect(!observed.urlDead)
    }
}
