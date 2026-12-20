import AVFoundation

/// Final stage of loading an item: install the built `AVPlayer`, wire its
/// observers, apply the start position, and start playback. Shared by the
/// single-stream, HLS, and composed paths (see +Engine / +HLS / +Composed).
extension PlayerState {
    func startPlayer(_ avPlayer: AVPlayer, for item: QueueItem) {
        player = avPlayer
        installPlaybackObservers()

        // Fetch + auto-skip SponsorBlock segments for this video.
        loadSponsorSegments(for: item.videoId)

        // Resume from saved position; a live stream is neither resumed nor remembered.
        let savedPos = RecentsPolicy.records(item) ? (recents?.getTimestamp(videoId: item.videoId) ?? 0) : 0

        // Add to recents
        if RecentsPolicy.records(item) {
            recents?.add(videoId: item.videoId, title: item.title, artist: item.artist, thumbnail: item.thumbnail, timestamp: savedPos, duration: item.duration, uploadedDate: item.uploadedDate)
        }

        // A requested start position (chapter jump, recovery, mode switch) takes
        // precedence over the saved-resume position. `.playerStarted` consumes it.
        if let target = lifecycle.startAt {
            log.event("play", "pendingSeek", fields: ["to": String(Int(target))])
            seekThenPlay(to: target)
        } else if savedPos > 10 {
            log.event("play", "resume", fields: ["from": String(Int(savedPos))])
            seekThenPlay(to: savedPos)
        } else {
            // Start the instant any media is buffered rather than waiting for
            // AVPlayer's default anti-stall margin — several silent seconds on a
            // proxied stream. The stall observer already recovers any underruns
            // this more eager start produces.
            player?.playImmediately(atRate: playbackSpeed)
        }
        apply(.playerStarted)  // .buffering until timeControlStatus reports .playing
        updateNowPlaying()
    }

    /// Land the seek before the first frame plays. A seek on a fresh item can
    /// "finish" at once by snapping to the nearest *loaded* position — 0:00
    /// before any segment index has arrived — and playing then starts from
    /// the top, the clock dropping with it. So the seek is exact (zero
    /// tolerance), a completion that did not land within a second of the
    /// target counts as missed and is re-issued once the item is ready, and
    /// time reports are ignored until it has landed (`handleProgress`). If it
    /// never lands (a dead stream), the watchdog reloads.
    func seekThenPlay(to position: Double) {
        currentTime = position
        seekingTo = position
        player?.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in self?.finishSeekThenPlay(finished: finished) }
        }
    }

    /// The seek completed: if it landed, start playing unless the user has
    /// since paused or stopped. Unfinished (superseded) or missed seeks keep
    /// the position pending for `resumePendingSeek`.
    /// `landed` is where the player reports it is; injectable for tests.
    func finishSeekThenPlay(finished: Bool, landed: Double? = nil) {
        guard finished, let target = seekingTo else { return }
        let landed = landed ?? player?.currentTime().seconds ?? .nan
        guard landed.isFinite, abs(landed - target) <= 1 else {
            log.event("play", "seek missed", fields: ["to": String(Int(target)), "at": landed.isFinite ? String(Int(landed)) : "invalid"])
            if player?.currentItem?.status == .readyToPlay { seekThenPlay(to: target) }
            return
        }
        seekingTo = nil
        guard phase.intendsToPlay else { return }
        player?.playImmediately(atRate: playbackSpeed)
    }

    /// The item reached `.readyToPlay` while a start position is still
    /// pending: seek again, now that the seek can be honored exactly.
    func resumePendingSeek() {
        guard let target = seekingTo else { return }
        log.event("play", "re-seek when ready", fields: ["to": String(Int(target))])
        seekThenPlay(to: target)
    }
}
