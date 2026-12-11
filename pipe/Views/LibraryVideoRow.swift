import SwiftUI

/// A `VideoRow` wired to the app's stores: watched/resume state from Recents,
/// play / queue / play next / cast through `Playback`, the bookmark through
/// `SavedStore`, and the download toggle through `DownloadCoordinator`. Feed and
/// Saved both render this, so a video looks and behaves the same in each.
struct LibraryVideoRow: View {
    let v: RelatedStream
    @ObservedObject var player: PlayerState
    @ObservedObject var recents: RecentsStore
    @ObservedObject var saved: SavedStore
    @ObservedObject var downloads: DownloadStore

    var body: some View {
        VideoRow(v: v, isCompleted: recents.isCompleted(videoId: v.videoId),
                 resumeTime: recents.resumeTime(videoId: v.videoId),
                 onPlay: { Task { await Playback.run(videoId: v.videoId, action: .play, player: player) } },
                 onQueue: { Playback.perform(QueueItem(pending: v), action: .queue, player: player) },
                 onPlayNext: { Playback.perform(QueueItem(pending: v), action: .playNext, player: player) },
                 onCast: { Playback.cast(videoId: v.videoId, player: player) },
                 isSaved: saved.isSaved(v.videoId), onToggleSave: { Haptics.tap(); saved.toggle(SavedItem(v)) },
                 isDownloaded: downloads.isDownloaded(v.videoId), onToggleDownload: { Haptics.tap(); toggleDownload() })
    }

    private func toggleDownload() {
        Task {
            await DownloadCoordinator.toggle(videoId: v.videoId, title: v.title, artist: v.uploaderName ?? "",
                                             thumbnail: v.thumbnail, duration: v.duration, downloads: downloads)
        }
    }
}
