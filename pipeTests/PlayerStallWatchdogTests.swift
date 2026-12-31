import Testing
import Foundation
import AVFoundation
@testable import pipe

/// The watchdog's wiring on the player: progress resets the clock, a quiet
/// player is reloaded through the lifecycle (keeping its position), and the
/// load-failure budget bounds it.
@MainActor
struct PlayerStallWatchdogTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func waitingPlayer() -> (PlayerState, RingBufferSink) {
        let buffer = RingBufferSink(capacity: 100)
        let player = isolatedPlayer()
        player.log = PlaybackLog(buffer: buffer, now: { Date(timeIntervalSince1970: 0) })
        // bad:// builds a player synchronously; the lifecycle is .buffering.
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 600)
        player.handleProgress(currentTime: 42, itemDuration: 600)
        player.disarmStallWatchdog()
        player.armStallWatchdog(now: t0)
        return (player, buffer)
    }

    private func quiet(_ engine: EngineState = .buffering) -> StallObservation {
        StallObservation(progress: StallProgress(position: 42, bufferedEnd: 42), engine: engine)
    }

    @Test func loadingArmsAndAudibleDisarms() {
        let (player, _) = waitingPlayer()
        #expect(player.phase == .buffering)
        #expect(player.stallWatchdog.isArmed)
        player.stallWatchdogTick(now: t0.addingTimeInterval(5), observed: quiet(.playing))
        #expect(!player.stallWatchdog.isArmed)
        // Any event while intending to play re-arms it, until the engine
        // itself is seen playing: a "playing" phase with a silent engine is
        // exactly the case after a dead resume.
        player.handleTimeControlStatus(.playing)
        #expect(player.stallWatchdog.isArmed)
        player.stallWatchdogTick(now: t0.addingTimeInterval(10), observed: quiet(.playing))
        #expect(!player.stallWatchdog.isArmed)
    }

    @Test func pausingDisarms() {
        let (player, _) = waitingPlayer()
        player.pause()
        #expect(!player.stallWatchdog.isArmed)
    }

    @Test func aBufferingEngineIsBelievedInsideTheBudget() {
        let (player, buffer) = waitingPlayer()
        player.stallWatchdogTick(now: t0.addingTimeInterval(10), observed: quiet())
        #expect(player.phase == .buffering)
        #expect(!buffer.exportText().contains("watchdog"))
    }

    @Test func aQuietBufferingEngineIsReloadedAtTheSamePositionAfterTheBudget() {
        let (player, buffer) = waitingPlayer()
        player.stallWatchdogTick(now: t0.addingTimeInterval(5), observed: quiet())
        player.stallWatchdogTick(now: t0.addingTimeInterval(StallWatchdogPolicy.budget + 1), observed: quiet())
        #expect(player.phase == .resolving)                 // re-resolving a fresh URL
        #expect(player.pendingSeek == 42)                   // from where it went quiet
        #expect(player.itemFailureRetries == 1)             // on the shared budget
        #expect(buffer.exportText().contains("[stall] watchdog reload"))
        #expect(buffer.exportText().contains("refreshing stale url"))
    }

    @Test func aRefusedURLIsReloadedOnTheFirstTick() {
        let (player, buffer) = waitingPlayer()
        let refused = StallObservation(progress: StallProgress(position: 42, bufferedEnd: 42), engine: .buffering, urlDead: true)
        player.stallWatchdogTick(now: t0.addingTimeInterval(5), observed: refused)
        #expect(player.phase == .resolving)
        #expect(player.pendingSeek == 42)
        #expect(buffer.exportText().contains("urlDead=true"))
    }

    @Test func progressResetsTheClock() {
        let (player, _) = waitingPlayer()
        player.stallWatchdogTick(now: t0.addingTimeInterval(5), observed: quiet())
        // Bytes arrive at t+19: the buffered range grows, so the budget restarts.
        let growing = StallObservation(progress: StallProgress(position: 42, bufferedEnd: 50), engine: .buffering)
        player.stallWatchdogTick(now: t0.addingTimeInterval(19), observed: growing)
        player.stallWatchdogTick(now: t0.addingTimeInterval(30), observed: growing)
        #expect(player.phase == .buffering)                 // 11 s quiet since the growth: wait
        player.stallWatchdogTick(now: t0.addingTimeInterval(19 + StallWatchdogPolicy.budget), observed: growing)
        #expect(player.phase == .resolving)
    }

    @Test func anIdleEngineIsReloadedAfterTheShortGrace() {
        let (player, _) = waitingPlayer()
        player.stallWatchdogTick(now: t0.addingTimeInterval(StallWatchdogPolicy.idleGrace), observed: quiet(.idle))
        #expect(player.phase == .resolving)
    }

    @Test func reloadsAreBoundedAndEndInFailed() {
        let (player, _) = waitingPlayer()
        player.itemFailureRetries = ItemFailurePolicy.maxRetries
        player.stallWatchdogTick(now: t0.addingTimeInterval(StallWatchdogPolicy.budget), observed: quiet())
        #expect(player.phase.isFailed)
        #expect(player.error?.contains(ItemFailurePolicy.stalledReason) == true)
        #expect(!player.stallWatchdog.isArmed)
    }

    @Test func tickWithoutAPlayerOnlyRestartsTheClock() {
        let player = isolatedPlayer()
        player.setPhase(.resolving)
        player.armStallWatchdog(now: t0)
        player.stallWatchdogTick(now: t0.addingTimeInterval(60))   // production tick, no AVPlayer yet
        #expect(player.stallWatchdog.silentSince == t0.addingTimeInterval(60))
        #expect(player.phase == .resolving)
    }

    @Test func tickWhileResolvingIgnoresThePreviousItemsPlayer() {
        // During a reload the only AVPlayer around is the old, paused one;
        // judging it (idle for 5 s) would restart the load for nothing.
        let (player, _) = waitingPlayer()
        player.setPhase(.resolving)
        #expect(player.player != nil)
        player.stallWatchdogTick(now: t0.addingTimeInterval(60))        // production tick
        #expect(player.phase == .resolving)
        #expect(player.stallWatchdog.silentSince == t0.addingTimeInterval(60))
    }

    @Test func tickWhileNotIntendingToPlayDisarms() {
        let (player, _) = waitingPlayer()
        player.setPhase(.paused)
        player.stallWatchdogTick(now: t0.addingTimeInterval(60), observed: quiet())
        #expect(!player.stallWatchdog.isArmed)
        #expect(player.phase == .paused)
    }

    @Test func stalledEventIsIgnoredOnceNotTryingToPlay() {
        let (player, _) = waitingPlayer()
        player.pause()
        let item = player.queue[0]
        player.apply(.stalled(item: item, at: 42, isLocal: false))
        #expect(player.phase == .paused)
    }
}
