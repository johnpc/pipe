import Testing
import Foundation
import AVKit
@testable import pipe

/// `PlayerState` tells its video surface about every player swap, so a PiP
/// window follows the current item; audio mode offers it nothing.
@MainActor
struct PlayerStateVideoSurfaceTests {
    private func playing(videoMode: Bool) -> PlayerState {
        let player = isolatedPlayer()
        player.videoMode = videoMode
        player.addToQueue(videoId: "a", url: "bad://a", title: "A", artist: "x", thumbnail: "", duration: 600)
        return player
    }

    @Test func videoModeHandsThePlayerToTheSurface() {
        let player = playing(videoMode: true)
        #expect(player.player != nil)
        #expect(player.videoSurface.player === player.player)
    }

    @Test func audioModeOffersNoVideo() {
        let player = playing(videoMode: false)
        #expect(player.player != nil)
        #expect(player.videoSurface.player == nil)
        player.videoMode = true
        #expect(player.videoSurface.player === player.player)
        player.videoMode = false
        #expect(player.videoSurface.player == nil)
    }

    @Test func aNewItemSwapsTheSurfaceAndStopRetiresIt() {
        let player = playing(videoMode: true)
        let first = player.player
        let pipSurface = AVPlayerViewController()
        player.videoSurface.attach(pipSurface, player: first ?? AVPlayer())
        player.videoSurface.playerViewControllerWillStartPictureInPicture(pipSurface)
        player.addToQueue(videoId: "b", url: "bad://b", title: "B", artist: "x", thumbnail: "", duration: 600)
        player.playNext()
        #expect(player.player != nil)
        #expect(player.player !== first)
        #expect(pipSurface.player === player.player)
        player.stop()
        #expect(pipSurface.player == nil)
    }
}
