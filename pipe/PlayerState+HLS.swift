import AVFoundation

/// Native HLS playback of YouTube's own master playlist. Video mode hands the
/// master to AVPlayer (which picks the variant and, via media selection, the
/// audio language — see +HLSLanguage). Audio mode plays just the chosen
/// language's audio rendition playlist, so no video is downloaded. Direct
/// googlevideo URLs stay as the fallback for instances that offer no `hls`.
extension PlayerState {
    func startHLS(_ item: QueueItem, generation: Int) {
        guard let master = URL(string: item.hlsUrl) else {
            log.event("play", "bad hls url", fields: ["videoId": item.videoId, "result": "failed"])
            apply(.unplayable(title: item.title))
            return
        }
        if videoMode {
            log.event("play", "hls video", fields: ["videoId": item.videoId])
            startPlayer(AVPlayer(url: master), for: item)
            return
        }
        let language = item.audioLanguage ?? pipedAudioLanguage
        // The lifecycle is in .loading (spinner + pause glyph) while the master is read.
        log.event("play", "hls audio", fields: ["videoId": item.videoId, "language": language])
        Task { [weak self] in
            let playlist = await HLSMasterLoader.audioPlaylist(master: master, preferred: language)
            await MainActor.run {
                // A newer load owns the player now (see +Composed for the same guard).
                guard let self, self.lifecycle.isCurrent(generation) else { return }
                self.startHLSAudio(item, master: master, playlist: playlist)
            }
        }
    }

    /// Build the audio-mode player from what the master read said. A refused
    /// master skips the player entirely: AVPlayer would take seconds to fail on
    /// the same dead URL — background time the hand-off cannot spare — so the
    /// lifecycle goes straight to the load-failure path and a fresh URL.
    func startHLSAudio(_ item: QueueItem, master: URL, playlist: HLSMasterLoader.AudioPlaylist) {
        switch playlist {
        case let .rendition(url):
            startPlayer(AVPlayer(url: url), for: item)
        case .useMaster:
            log.event("play", "hls audio rendition missing, using master", fields: ["videoId": item.videoId])
            startPlayer(AVPlayer(url: master), for: item)
        case let .dead(status):
            log.event("play", "hls master dead", fields: ["videoId": item.videoId, "status": String(status)])
            apply(.loadFailed(item: item, reason: ItemFailurePolicy.reason(httpStatus: status), isLocal: false))
        }
    }
}
