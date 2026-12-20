import MediaPlayer

/// Lock screen / Control Center / headphone commands. The app's own `AVPlayer`
/// is the system's Now Playing client, so these arrive in-process and act at
/// once. Each is logged on receipt — a tap that "did nothing" can then be told
/// apart from one that never reached the app.
extension PlayerState {
    func setupRemoteCommands() {
        let cmd = MPRemoteCommandCenter.shared()
        cmd.playCommand.addTarget(handler: remoteHandler("play") { $0.resume() })
        cmd.pauseCommand.addTarget(handler: remoteHandler("pause") { $0.pause() })
        cmd.togglePlayPauseCommand.addTarget(handler: remoteHandler("togglePlayPause") { $0.togglePlayPause() })
        cmd.skipForwardCommand.preferredIntervals = [10]
        cmd.skipForwardCommand.addTarget(handler: remoteHandler("skipForward") { $0.skip(10) })
        cmd.skipBackwardCommand.preferredIntervals = [10]
        cmd.skipBackwardCommand.addTarget(handler: remoteHandler("skipBackward") { $0.skip(-10) })
        cmd.nextTrackCommand.addTarget(handler: remoteHandler("nextTrack") { $0.playNext() })
        cmd.previousTrackCommand.addTarget(handler: remoteHandler("previousTrack") { $0.playPrevious() })
        // Lock-screen / Control Center scrubbing.
        cmd.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            return self.handleRemoteCommand("seek", fields: ["to": String(Int(e.positionTime))]) { $0.seek(to: e.positionTime) }
        }
    }

    /// A command handler that logs, runs `action`, and reports success.
    private func remoteHandler(_ name: String, _ action: @escaping (PlayerState) -> Void) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { [weak self] _ in
            guard let self else { return .commandFailed }
            return self.handleRemoteCommand(name, action)
        }
    }

    /// Log the command with the phase it found, run it, and tell the system it
    /// was handled.
    @discardableResult
    func handleRemoteCommand(_ name: String, fields: [String: String] = [:], _ action: (PlayerState) -> Void) -> MPRemoteCommandHandlerStatus {
        var tagged = fields
        tagged["phase"] = phase.label
        log.event("remote", name, fields: tagged)
        action(self)
        return .success
    }
}
