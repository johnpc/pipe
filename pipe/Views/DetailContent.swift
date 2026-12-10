import SwiftUI

/// The loaded body of a video's detail page: header (thumbnail, title, uploader,
/// play/queue actions), chapters, description, and related videos. The comments
/// section lives in DetailView so it is one view across the loading → loaded
/// flip (fetched once, no flicker). Extracted so each file keeps one purpose.
struct DetailContent: View {
    let videoId: String
    let stream: StreamResponse
    @ObservedObject var player: PlayerState
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if ChaptersLogic.hasChapters(stream.chapters), let chapters = stream.chapters {
                ChaptersView(chapters: chapters, current: player.currentVideoId == videoId ? player.currentChapterTitle : nil) { seekToChapter($0) }
            }
            if let d = stream.description {
                Text(HTMLText.attributed(d)).font(.body).tint(.accentColor)
            }
            if let related = stream.relatedStreams, !related.isEmpty {
                RelatedVideosView(related: related, player: player, navigable: true)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            AsyncImage(url: URL(string: stream.thumbnailUrl)) { $0.resizable().scaledToFill() } placeholder: { Color.gray }
                .frame(width: RowMetrics.headerArt(sizeClass).width, height: RowMetrics.headerArt(sizeClass).height)
                .clipped().cornerRadius(8)
            VStack(alignment: .leading, spacing: 8) {
                Text(stream.title).font(.headline)
                Text(stream.uploader).foregroundStyle(.secondary)
                if stream.livestream == true {
                    Label("Live now", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption).bold().foregroundStyle(.red)
                        .accessibilityIdentifier("detailLive")
                }
                DetailActionButtons(onPlay: { run(.play) }, onQueue: { run(.queue) })
            }
        }
    }

    private func run(_ action: Playback.Action) {
        Playback.apply(Playback.resolve(stream, videoId: videoId), action: action, to: player)
    }

    private func seekToChapter(_ chapter: Chapter) {
        let resolved = Playback.resolve(stream, videoId: videoId)
        player.registerChapters(resolved.chapters, for: videoId)
        player.jumpTo(videoId: videoId, url: resolved.url, audioUrl: resolved.audioUrl, title: resolved.title, artist: resolved.artist, thumbnail: resolved.thumbnail, duration: resolved.duration, startAt: Double(chapter.start))
    }
}
