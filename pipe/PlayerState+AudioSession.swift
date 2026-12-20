import AVFoundation

/// Audio-session event handling: pause/resume around interruptions (calls,
/// Siri, a lost Bluetooth route) and pause when headphones are unplugged.
/// Decisions live in the pure `AudioSessionPolicy`; this wires the
/// notifications to the player and logs each one with its reason, so a
/// lock-screen tap that "did nothing" can be read back from the device log.
extension PlayerState {
    func observeAudioSession() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleInterruption(_:)),
                           name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(handleRouteChange(_:)),
                           name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(handleMediaServicesReset),
                           name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
    }

    @objc func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        let reason = AudioSessionPolicy.interruptionReasonName(info[AVAudioSessionInterruptionReasonKey] as? UInt)
        switch type {
        case .began:
            wasPlayingBeforeInterruption = isPlaying
            log.event("interruption", "began", fields: ["wasPlaying": String(isPlaying), "reason": reason])
            // A route disconnect never sends `.ended`: nothing here waits for it.
            pause()
        case .ended:
            let opts = (info[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0
            let willResume = AudioSessionPolicy.shouldResumeAfterInterruption(optionsRawValue: opts, wasPlaying: wasPlayingBeforeInterruption)
            log.event("interruption", "ended", fields: ["resume": String(willResume), "reason": reason])
            if willResume {
                setupAudioSession()
                resume()
            }
        @unknown default:
            break
        }
    }

    @objc func handleRouteChange(_ note: Notification) {
        guard let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt else { return }
        let name = AudioSessionPolicy.routeChangeReasonName(reason)
        if AudioSessionPolicy.shouldPauseOnRouteChange(reasonRawValue: reason) {
            log.event("route", "pause on change", fields: ["reason": name])
            pause()
        } else {
            log.event("route", "change", fields: ["reason": name, "playing": String(isPlaying)])
        }
    }

    /// The media server restarted under us (rare: a daemon crash). Every
    /// `AVPlayer` is dead afterwards and must be rebuilt, so drop ours and show
    /// Play: the next tap takes `resume()`'s "no player" path and builds fresh.
    @objc func handleMediaServicesReset() {
        log.event("audioSession", "media services reset", fields: ["phase": phase.label])
        teardownPlaybackObservers()
        releaseCurrentPlayer()
        composedLoader = nil
        apply(.pause)
        updateNowPlaying()
    }

    func setupAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Logged, never swallowed: a refused activation during a background
            // hand-off is otherwise invisible — the item simply never plays.
            log.event("audioSession", "activate failed", fields: ["error": error.localizedDescription])
        }
    }
}
