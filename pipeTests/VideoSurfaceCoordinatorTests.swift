import Testing
import Foundation
import AVKit
@testable import pipe

/// The video surfaces (inline + PiP) follow the player the store is on; the
/// inline one is emptied while backgrounded so iOS doesn't pause the audio.
@MainActor
struct VideoSurfaceCoordinatorTests {
    private let center = NotificationCenter()
    private let buffer = RingBufferSink(capacity: 50)

    private func attached() -> (VideoSurfaceCoordinator, AVPlayerViewController, AVPlayer) {
        let coordinator = VideoSurfaceCoordinator(log: PlaybackLog(buffer: buffer), center: center)
        let controller = AVPlayerViewController()
        let player = AVPlayer()
        coordinator.attach(controller, player: player)
        return (coordinator, controller, player)
    }

    @Test func attachShowsThePlayerOnce() {
        let (coordinator, controller, player) = attached()
        #expect(controller.player === player)
        coordinator.attach(controller, player: player)  // same player: no churn
        #expect(controller.player === player)
        let other = AVPlayer()
        coordinator.attach(controller, player: other)
        #expect(controller.player === other)
        #expect(coordinator.player === other)
    }

    @Test func backgroundingDetachesAndForegroundingReattaches() {
        let (coordinator, controller, player) = attached()
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(controller.player == nil)
        #expect(coordinator.player === player)  // remembered for the return trip
        #expect(buffer.exportText().contains("[video] detach for background"))
        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        #expect(controller.player === player)
        #expect(buffer.exportText().contains("[video] reattach"))
    }

    @Test func aSwapWhileDetachedLandsOnReturn() {
        let (coordinator, controller, _) = attached()
        coordinator.didEnterBackground()
        let next = AVPlayer()
        coordinator.show(next)
        #expect(controller.player == nil)  // still backgrounded: keep the surface empty
        coordinator.willEnterForeground()
        #expect(controller.player === next)
    }

    @Test func pictureInPictureKeepsItsPlayerWhileBackgrounded() {
        let (coordinator, controller, player) = attached()
        coordinator.playerViewControllerWillStartPictureInPicture(controller)
        #expect(coordinator.isPiPActive)
        coordinator.didEnterBackground()
        #expect(controller.player === player)
        coordinator.playerViewControllerDidStopPictureInPicture(controller)
        #expect(!coordinator.isPiPActive)
        coordinator.didEnterBackground()
        #expect(controller.player == nil)
        #expect(buffer.exportText().contains("[pip] start"))
        #expect(buffer.exportText().contains("[pip] stop"))
    }

    /// The bug: a new item is a new AVPlayer; the PiP window used to keep the
    /// old one (frozen) because only the on-screen SwiftUI view fed it.
    @Test func newItemFollowsIntoTheActivePiPWindow() {
        let (coordinator, controller, _) = attached()
        coordinator.playerViewControllerWillStartPictureInPicture(controller)
        let next = AVPlayer()
        coordinator.show(next)
        #expect(controller.player === next)
        #expect(buffer.exportText().contains("[video] swap pip=1"))
    }

    @Test func pipWindowRidesThroughTheGapBetweenItems() {
        let (coordinator, controller, player) = attached()
        coordinator.playerViewControllerWillStartPictureInPicture(controller)
        coordinator.show(nil)  // old player released, next one not built yet
        #expect(controller.player === player)
        #expect(coordinator.player == nil)
        let next = AVPlayer()
        coordinator.show(next)
        #expect(controller.player === next)
    }

    @Test func retireEmptiesThePiPWindowToo() {
        let (coordinator, controller, _) = attached()
        coordinator.playerViewControllerWillStartPictureInPicture(controller)
        coordinator.retire()
        #expect(controller.player == nil)
        #expect(coordinator.player == nil)
        #expect(buffer.exportText().contains("[video] retire pip=1"))
    }

    /// The sheet that hosted the PiP surface is dismissed and reopened: the
    /// new inline surface and the floating window both show the current item.
    @Test func pipWindowOutlivesItsDismissedSurface() {
        let (coordinator, pipSurface, player) = attached()
        coordinator.playerViewControllerWillStartPictureInPicture(pipSurface)
        let reopened = AVPlayerViewController()
        coordinator.attach(reopened, player: player)
        #expect(reopened.player === player)
        let next = AVPlayer()
        coordinator.show(next)
        #expect(pipSurface.player === next)
        #expect(reopened.player === next)
        coordinator.playerViewControllerDidStopPictureInPicture(reopened)  // not the PiP one: ignored
        #expect(coordinator.isPiPActive)
        coordinator.playerViewControllerDidStopPictureInPicture(pipSurface)
        #expect(!coordinator.isPiPActive)
    }

    @Test func clearWithoutPiPEmptiesTheInlineSurface() {
        let (coordinator, controller, _) = attached()
        coordinator.show(nil)
        #expect(controller.player == nil)
        #expect(buffer.exportText().contains("[video] clear pip=0"))
        coordinator.show(nil)  // unchanged: no second event
        #expect(buffer.exportText().components(separatedBy: "[video] clear").count == 2)
    }

    @Test func aFailedPiPStartIsForgotten() {
        let (coordinator, controller, _) = attached()
        coordinator.playerViewControllerWillStartPictureInPicture(controller)
        coordinator.playerViewController(controller, failedToStartPictureInPictureWithError: URLError(.unknown))
        #expect(!coordinator.isPiPActive)
        #expect(buffer.exportText().contains("[pip] failed"))
    }

    @Test func foregroundWithoutADetachIsANoop() {
        let (coordinator, controller, player) = attached()
        coordinator.willEnterForeground()
        #expect(controller.player === player)
        #expect(!buffer.exportText().contains("reattach"))
    }

    @Test func lifecycleWithoutASurfaceIsANoop() {
        let coordinator = VideoSurfaceCoordinator(log: PlaybackLog(buffer: buffer), center: center)
        coordinator.didEnterBackground()
        coordinator.willEnterForeground()
        #expect(buffer.exportText().isEmpty)
    }

    @Test func surfaceUsesTheSharedCoordinator() {
        let coordinator = VideoSurfaceCoordinator(log: PlaybackLog(buffer: buffer), center: center)
        let surface = PiPVideoPlayer(player: AVPlayer(), surface: coordinator)
        #expect(surface.makeCoordinator() === coordinator)
    }
}
