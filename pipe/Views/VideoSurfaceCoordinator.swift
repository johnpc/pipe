import AVKit

/// Decides which `AVPlayer` the video surfaces show: the inline surface in the
/// full player and the floating Picture-in-Picture window. Owned by
/// `PlayerState` (one per app), so it outlives the SwiftUI view that created
/// a surface: every item is a fresh `AVPlayer`, and the sheet that hosted the
/// surface may be gone, yet the PiP window must follow the player now playing
/// instead of freezing on the previous item's torn-down one.
///
/// It also keeps audio going when the app is backgrounded with the surface on
/// screen. iOS pauses any player still attached to an on-screen video view when
/// the app leaves the foreground — unless PiP takes it over — so the player is
/// detached on background and reattached on return.
@MainActor
final class VideoSurfaceCoordinator: NSObject, AVPlayerViewControllerDelegate {
    private let log: PlaybackLog
    private let center: NotificationCenter
    /// The inline surface on screen (SwiftUI creates and owns it).
    private(set) weak var controller: AVPlayerViewController?
    /// The controller whose video floats in PiP. Held strongly while PiP runs:
    /// its SwiftUI host may be dismissed, and it must still receive swaps.
    private(set) var pipController: AVPlayerViewController?
    /// What the surfaces should show (nil: no video to show).
    private(set) var player: AVPlayer?
    /// The inline surface was emptied for a background stint without PiP.
    private(set) var detachedForBackground = false
    private var observers: [NSObjectProtocol] = []

    var isPiPActive: Bool { pipController != nil }

    init(log: PlaybackLog = .shared, center: NotificationCenter = .default) {
        self.log = log
        self.center = center
        super.init()
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didEnterBackground() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willEnterForeground() }
            },
        ]
    }

    deinit { observers.forEach { center.removeObserver($0) } }

    /// Bind the on-screen surface and show `player` in it (a no-op when it
    /// already does).
    func attach(_ controller: AVPlayerViewController, player: AVPlayer) {
        self.controller = controller
        self.player = player
        sync()
    }

    /// The store changed players: a new item, a mode switch, or a stop. Every
    /// surface follows. A `nil` empties the inline surface only — between two
    /// items the old player is released seconds before the next one exists,
    /// and the PiP window must ride through that gap on its last frame rather
    /// than close; `retire()` ends it for good.
    func show(_ player: AVPlayer?) {
        guard self.player !== player else { return }
        self.player = player
        sync()
        log.event("video", player == nil ? "clear" : "swap", fields: ["pip": isPiPActive ? "1" : "0"])
    }

    /// Playback stopped for good: empty every surface, PiP window included.
    func retire() {
        player = nil
        pipController?.player = nil
        sync()
        log.event("video", "retire", fields: ["pip": isPiPActive ? "1" : "0"])
    }

    /// Push `player` onto the surfaces that should currently show it.
    private func sync() {
        if let controller, controller !== pipController, !detachedForBackground, controller.player !== player { controller.player = player }
        if let pipController, let player, pipController.player !== player { pipController.player = player }
    }

    func didEnterBackground() {
        guard !isPiPActive, let controller, controller.player != nil else { return }
        detachedForBackground = true
        controller.player = nil
        log.event("video", "detach for background")
    }

    func willEnterForeground() {
        guard detachedForBackground else { return }
        detachedForBackground = false
        sync()
        log.event("video", "reattach")
    }

    func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        pipController = playerViewController
        log.event("pip", "start")
    }

    func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        guard playerViewController === pipController else { return }
        pipController = nil
        log.event("pip", "stop")
    }

    func playerViewController(_ playerViewController: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error) {
        if playerViewController === pipController { pipController = nil }
        log.event("pip", "failed", fields: ["error": error.localizedDescription])
    }
}
