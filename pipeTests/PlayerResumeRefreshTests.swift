import Testing
import Foundation
import AVFoundation
@testable import pipe

/// Play after a long pause rebuilds the item from a fresh URL at the same
/// position; a short pause resumes the existing player.
@MainActor
struct PlayerResumeRefreshTests {
    private func pausedPlayer() -> (PlayerState, RingBufferSink) {
        let buffer = RingBufferSink(capacity: 100)
        let player = isolatedPlayer()
        player.log = PlaybackLog(buffer: buffer, now: { Date(timeIntervalSince1970: 0) })
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 600)
        player.handleTimeControlStatus(.playing)
        player.handleProgress(currentTime: 120, itemDuration: 600)
        player.pause()
        return (player, buffer)
    }

    @Test func pauseStampsWhenItBegan() {
        let (player, _) = pausedPlayer()
        #expect(player.pausedAt != nil)
        #expect(player.player != nil)
    }

    @Test func shortPauseResumesTheExistingPlayer() {
        let (player, buffer) = pausedPlayer()
        player.resume()
        #expect(player.phase == .playing)
        #expect(player.pausedAt == nil)
        #expect(buffer.exportText().contains("[transport] resume"))
        #expect(!buffer.exportText().contains("refresh on resume"))
    }

    @Test func longPauseRebuildsFromAFreshURLAtTheSamePosition() {
        let (player, buffer) = pausedPlayer()
        player.pausedAt = Date().addingTimeInterval(-(StreamFreshness.resumeRefreshAfter + 1))
        player.resume()
        #expect(player.phase == .resolving)
        #expect(player.pendingSeek == 120)
        #expect(player.pausedAt == nil)
        #expect(buffer.exportText().contains("refresh on resume"))
        #expect(buffer.exportText().contains("refreshing stale url"))
    }

    @Test func agedURLRebuildsEvenAfterAShortPause() {
        let (player, buffer) = pausedPlayer()
        player.queue[0].resolvedAt = Date().addingTimeInterval(-(StreamFreshness.maxAge + 1))
        player.resume()
        #expect(player.phase == .resolving)
        #expect(buffer.exportText().contains("refresh on resume"))
    }

    @Test func thresholdOverrideMakesEveryPauseLong() {
        let (player, _) = pausedPlayer()
        player.resumeRefreshAfter = 0
        player.resume()
        #expect(player.phase == .resolving)
        #expect(player.pendingSeek == 120)
    }

    @Test func positionNearTheStartIsNotCarried() {
        let (player, _) = pausedPlayer()
        player.handleProgress(currentTime: 0.5, itemDuration: 600)
        player.resumeRefreshAfter = 0
        player.resume()
        #expect(player.phase == .resolving)
        #expect(player.pendingSeek == nil)
    }

    @Test func newItemClearsThePauseStamp() {
        let (player, _) = pausedPlayer()
        player.addToQueue(videoId: "b", url: "bad://b", title: "B", artist: "x", thumbnail: "", duration: 60)
        player.playNext()
        #expect(player.phase == .buffering)
        #expect(player.pausedAt == nil)
        // A later pause stamps afresh.
        player.pause()
        #expect(player.pausedAt != nil)
    }

    @Test func anExternalPauseIsStampedToo() {
        // PiP or iOS pausing the AVPlayer directly never calls pause(); the
        // adopted status must still start the clock, or a long external pause
        // would resume a dead player.
        let (player, _) = pausedPlayer()
        player.pausedAt = nil
        player.setPhase(.playing)
        player.handleTimeControlStatus(.paused)
        #expect(player.phase == .paused)
        #expect(player.pausedAt != nil)
    }

    @Test func defaultThresholdComesFromThePolicy() {
        let player = isolatedPlayer()
        #expect(player.resumeRefreshAfter == StreamFreshness.resumeRefreshAfter)
    }

    @Test func timeReportsBelowAPendingSeekAreIgnoredUntilItLands() {
        // A fresh player reports 0:00 until the queued seek is honored; the
        // clock must hold the position playback is about to continue from.
        let (player, _) = pausedPlayer()
        player.seekThenPlay(to: 120)
        #expect(player.currentTime == 120)
        player.handleProgress(currentTime: 0, itemDuration: 600)
        player.handleProgress(currentTime: 1, itemDuration: 600)
        #expect(player.currentTime == 120)
        player.handleProgress(currentTime: 120.4, itemDuration: 600)   // the seek landed
        #expect(player.currentTime == 120.4)
        #expect(player.seekingTo == nil)
        player.handleProgress(currentTime: 0.5, itemDuration: 600)      // a later genuine report is honored
        #expect(player.currentTime == 0.5)
    }

    @Test func invalidTimeReportsAreIgnored() {
        // Before a fresh item is ready the player reports an invalid time; it
        // must neither reach the clock nor count as the pending seek landing.
        let (player, _) = pausedPlayer()
        player.seekThenPlay(to: 120)
        player.handleProgress(currentTime: .nan, itemDuration: nil)
        #expect(player.currentTime == 120)
        #expect(player.seekingTo == 120)
        player.handleProgress(currentTime: -1, itemDuration: nil)
        #expect(player.currentTime == 120)
        player.seekingTo = nil
        player.handleProgress(currentTime: .infinity, itemDuration: 600)
        #expect(player.currentTime == 120)
    }

    @Test func aLandedSeekPlaysOnlyWhileIntendingToPlay() {
        // A fresh AVPlayer sits at 0, so a target within a second of it lands.
        let (player, _) = pausedPlayer()
        player.seekThenPlay(to: 50)
        player.finishSeekThenPlay(finished: true, landed: 50.4)   // paused: lands, but no play
        #expect(player.seekingTo == nil)
        #expect(player.phase == .paused)
        player.setPhase(.buffering)
        player.seekThenPlay(to: 60)
        player.finishSeekThenPlay(finished: true, landed: 59.6)   // intends to play: starts the player
        #expect(player.seekingTo == nil)
        #expect(player.player?.rate != nil)
    }

    @Test func aSeekThatSnappedElsewhereStaysPending() {
        // On a not-yet-loaded item AVPlayer "finishes" a seek at the nearest
        // loaded position (0:00); playing then would start from the top.
        let (player, buffer) = pausedPlayer()
        player.setPhase(.buffering)
        player.seekThenPlay(to: 90)
        player.finishSeekThenPlay(finished: true, landed: 0)     // the player still reports 0 → missed
        #expect(player.seekingTo == 90)
        #expect(buffer.exportText().contains("seek missed at=0 to=90"))
        player.finishSeekThenPlay(finished: true, landed: .nan)  // an invalid time is a miss too
        #expect(player.seekingTo == 90)
        #expect(buffer.exportText().contains("at=invalid"))
        player.handleProgress(currentTime: 0, itemDuration: nil)
        #expect(player.currentTime == 90)
    }

    @Test func anUnfinishedSeekKeepsThePositionPendingUntilTheItemIsReady() {
        let (player, buffer) = pausedPlayer()
        player.setPhase(.buffering)
        player.seekThenPlay(to: 90)
        player.finishSeekThenPlay(finished: false)    // superseded or not ready
        #expect(player.seekingTo == 90)
        player.resumePendingSeek()
        #expect(player.seekingTo == 90)
        #expect(buffer.exportText().contains("re-seek when ready to=90"))
        player.seekingTo = nil
        player.resumePendingSeek()                      // nothing pending: no-op
        #expect(buffer.exportText().components(separatedBy: "re-seek when ready").count == 2)
    }
}
