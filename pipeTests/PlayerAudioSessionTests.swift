import Testing
import Foundation
import AVFoundation
import MediaPlayer
@testable import pipe

@MainActor
struct PlayerAudioSessionTests {

    private func interruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions = []) -> Notification {
        Notification(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: type.rawValue,
            AVAudioSessionInterruptionOptionKey: options.rawValue,
        ])
    }

    private func routeChange(_ reason: AVAudioSession.RouteChangeReason) -> Notification {
        Notification(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: reason.rawValue,
        ])
    }

    @Test func interruptionBeganPausesAndRemembersState() {
        let player = isolatedPlayer()
        player.setPhase(.playing)
        player.handleInterruption(interruption(.began))
        #expect(player.isPlaying == false)
        #expect(player.wasPlayingBeforeInterruption == true)
    }

    @Test func interruptionEndedResumesWhenShouldResume() {
        let player = isolatedPlayer()
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 10)
        player.handleInterruption(interruption(.began))     // captures wasPlaying = true
        #expect(player.isPlaying == false)
        player.handleInterruption(interruption(.ended, options: .shouldResume))
        #expect(player.isPlaying == true)
    }

    @Test func interruptionEndedDoesNotResumeWithoutOption() {
        let player = isolatedPlayer()
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 10)
        player.handleInterruption(interruption(.began))
        player.handleInterruption(interruption(.ended)) // no .shouldResume
        #expect(player.isPlaying == false)
    }

    @Test func routeChangePausesWhenHeadphonesUnplugged() {
        let player = isolatedPlayer()
        player.setPhase(.playing)
        player.handleRouteChange(routeChange(.oldDeviceUnavailable))
        #expect(player.isPlaying == false)
    }

    @Test func routeChangeIgnoresOtherReasons() {
        let player = isolatedPlayer()
        player.setPhase(.playing)
        player.handleRouteChange(routeChange(.newDeviceAvailable))
        #expect(player.isPlaying == true)
    }

    @Test func malformedNotificationsAreIgnored() {
        let player = isolatedPlayer()
        player.setPhase(.playing)
        player.handleInterruption(Notification(name: AVAudioSession.interruptionNotification))
        player.handleRouteChange(Notification(name: AVAudioSession.routeChangeNotification))
        #expect(player.isPlaying == true)
    }

    private func playerWithLog() -> (PlayerState, RingBufferSink) {
        let buffer = RingBufferSink(capacity: 100)
        let player = isolatedPlayer()
        player.log = PlaybackLog(buffer: buffer, now: { Date(timeIntervalSince1970: 0) })
        return (player, buffer)
    }

    @Test func interruptionLogsItsReason() {
        let (player, buffer) = playerWithLog()
        player.setPhase(.playing)
        var info: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
        info[AVAudioSessionInterruptionReasonKey] = AVAudioSession.InterruptionReason.routeDisconnected.rawValue
        player.handleInterruption(Notification(name: AVAudioSession.interruptionNotification, object: nil, userInfo: info))
        #expect(player.isPlaying == false)
        #expect(player.pausedAt != nil)
        #expect(buffer.exportText().contains("[interruption] began reason=routeDisconnected wasPlaying=true"))
    }

    @Test func everyRouteChangeIsLoggedByName() {
        let (player, buffer) = playerWithLog()
        player.setPhase(.playing)
        player.handleRouteChange(routeChange(.newDeviceAvailable))
        #expect(buffer.exportText().contains("[route] change playing=true reason=newDeviceAvailable"))
        player.handleRouteChange(routeChange(.oldDeviceUnavailable))
        #expect(buffer.exportText().contains("[route] pause on change reason=oldDeviceUnavailable"))
    }

    @Test func mediaServicesResetDropsThePlayerSoPlayRebuilds() {
        let (player, buffer) = playerWithLog()
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 10)
        player.handleTimeControlStatus(.playing)
        #expect(player.player != nil)
        player.handleMediaServicesReset()
        #expect(player.player == nil)
        #expect(player.phase == .paused)
        #expect(buffer.exportText().contains("[audioSession] media services reset phase=Playing"))
        player.resume()                          // the "no player" path: a fresh build
        #expect(player.player != nil)
        #expect(player.isPlaying)
    }

    @Test func mediaServicesResetWhileIdleStaysIdle() {
        let (player, _) = playerWithLog()
        player.handleMediaServicesReset()
        #expect(player.phase == .idle)
    }

    @Test func remoteCommandsAreLoggedOnReceiptAndSucceed() {
        let (player, buffer) = playerWithLog()
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 10)
        var ran = false
        let status = player.handleRemoteCommand("seek", fields: ["to": "30"]) { _ in ran = true }
        #expect(status == .success)
        #expect(ran)
        #expect(buffer.exportText().contains("[remote] seek phase=Buffering to=30"))
    }

    @Test func activatingTheSessionNeverThrows() {
        // Unit tests run without an audio server; the failure is logged, not fatal.
        let (player, _) = playerWithLog()
        player.setupAudioSession()
        #expect(player.phase == .idle)
    }
}
