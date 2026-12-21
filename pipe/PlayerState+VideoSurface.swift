import AVFoundation

/// Keeps the video surfaces (inline + Picture-in-Picture) on the player now
/// playing. Each item is a new `AVPlayer`, so the surfaces are told on every
/// swap; audio mode has no video to show, so they get nothing.
extension PlayerState {
    func syncVideoSurface() {
        let eligible = PiPLogic.isEligible(videoMode: videoMode, hasPlayer: player != nil)
        videoSurface.show(eligible ? player : nil)
    }
}
