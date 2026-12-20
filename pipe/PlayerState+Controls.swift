import AVFoundation

/// Transport controls invoked by the UI and remote commands: play/pause, skip,
/// seek, and chapter jumps.
extension PlayerState {
    func togglePlayPause() { if isPlaying { pause() } else { resume() } }

    func resume() {
        // While casting, drive the receiver rather than a local player. If no
        // item has been loaded onto the TV yet, load the current one.
        if isCasting {
            // Load onto the receiver if it has nothing yet (`currentVideoId` is
            // non-nil right after a queue restore, so it can't be the signal).
            if castLoadedVideoId == nil, currentIndex >= 0, currentIndex < queue.count {
                playItem(queue[currentIndex])
            } else {
                cast?.play()
                apply(.resume)
            }
            log.event("cast", "resume", fields: ["at": String(Int(currentTime))])
            updateNowPlaying()
            return
        }
        guard currentIndex >= 0, currentIndex < queue.count else { return }
        let item = queue[currentIndex]
        defer { pausedAt = nil }
        // A failed item has a dead player: pressing play means "try again", so
        // start over with a fresh URL (the retry budget was reset at give-up).
        if phase.isFailed {
            log.event("transport", "retry after failure", fields: ["videoId": item.videoId])
            playItem(item, refresh: .force)
            return
        }
        // After a cold launch the queue is restored but no AVPlayer exists yet;
        // start the current item instead of a silent no-op.
        if player == nil {
            playItem(item)
            return
        }
        // A long pause (or an aged URL): the paused player's connection is
        // likely dead, and play() on it is silent with no error to recover
        // from. Rebuild from a fresh URL at the same position instead.
        if needsRefreshOnResume(item) {
            log.event("transport", "refresh on resume", fields: [
                "at": String(Int(currentTime)),
                "pausedFor": String(Int(pausedAt.map { Date().timeIntervalSince($0) } ?? -1)),
            ])
            if currentTime > 1 { apply(.startAt(currentTime)) }
            playItem(item, refresh: .force)
            return
        }
        // An interruption (a call, a lost route) may have left the session
        // inactive; make sure it is ours again before asking for audio.
        setupAudioSession()
        // Resume without waiting for AVPlayer's anti-stall buffer margin.
        player?.playImmediately(atRate: playbackSpeed)
        apply(.resume)
        log.event("transport", "resume", fields: ["at": String(Int(currentTime))])
        updateNowPlaying()
    }

    /// Whether Play should re-resolve `item` rather than resume its player
    /// (see `StreamFreshness.shouldRefreshOnResume`).
    func needsRefreshOnResume(_ item: QueueItem, now: Date = Date()) -> Bool {
        StreamFreshness.shouldRefreshOnResume(
            resolvedAt: item.resolvedAt, pausedAt: pausedAt, now: now,
            isLocal: downloads?.localURLString(for: item.videoId) != nil, threshold: resumeRefreshAfter)
    }

    func pause() {
        if isCasting { cast?.pause() } else { player?.pause() }
        pausedAt = Date()
        apply(.pause)
        log.event("transport", "pause", fields: ["at": String(Int(currentTime))])
        updateNowPlaying()
    }

    func play(videoId: String, urlString: String, audioUrl: String = "", castUrl: String = "", videoOnlyUrl: String = "", hlsUrl: String = "", title: String?, artist: String?, thumbnail: String?, duration: Int = 0, uploadedDate: String? = nil, isLive: Bool = false) {
        // Already queued: play it in place (with the fresh URLs) instead of
        // inserting a duplicate entry for the same video.
        if let existing = queue.firstIndex(where: { $0.videoId == videoId }) {
            queue[existing].url = urlString
            queue[existing].audioUrl = audioUrl
            queue[existing].castUrl = castUrl
            queue[existing].videoOnlyUrl = videoOnlyUrl
            queue[existing].hlsUrl = hlsUrl
            queue[existing].isLive = isLive
            queue[existing].resolvedAt = Date()
            playIndex(existing)
            return
        }
        let item = QueueItem(videoId: videoId, title: title ?? "", artist: artist ?? "", thumbnail: thumbnail ?? "", url: urlString, audioUrl: audioUrl, castUrl: castUrl, videoOnlyUrl: videoOnlyUrl, hlsUrl: hlsUrl, duration: duration, uploadedDate: uploadedDate, isLive: isLive)
        queue.insert(item, at: 0)
        playIndex(0)
    }

    func setSpeed(_ speed: Float) {
        playbackSpeed = speed
        defaults.set(speed, forKey: speedKey)
        if isPlaying { player?.rate = speed }
        updateNowPlaying()
    }

    func skip(_ seconds: Double) {
        // Duration can be 0 before the item reports it (cold restore, still
        // loading); clamping to it would snap every forward skip back to 0:00.
        let upper = duration > 0 ? duration : .greatestFiniteMagnitude
        seek(to: max(0, min(currentTime + seconds, upper)))
    }

    func seek(to time: Double) {
        if isCasting { cast?.seek(to: time) } else { player?.seek(to: CMTime(seconds: time, preferredTimescale: 1)) }
        log.event("transport", "seek", fields: ["from": String(Int(currentTime)), "to": String(Int(time))])
        currentTime = time
        updateNowPlaying()
    }

    /// Jump to a video at a specific start time (used for chapter navigation).
    /// Seeks in place if it's already the current item; otherwise starts it at
    /// the given offset.
    func jumpTo(videoId: String, url: String, audioUrl: String = "", title: String, artist: String, thumbnail: String, duration: Int, startAt: Double) {
        if currentVideoId == videoId, player != nil {
            seek(to: startAt)
            if !isPlaying { resume() }
            return
        }
        apply(.startAt(startAt))
        play(videoId: videoId, urlString: url, audioUrl: audioUrl, title: title, artist: artist, thumbnail: thumbnail, duration: duration)
    }
}
