import SwiftUI

/// The Saved tab: videos bookmarked for later, newest first. A row navigates to
/// the video's detail page without playing it; the play / queue buttons and the
/// bookmark (which un-saves) are the row's actions, as on every other list.
struct SavedView: View {
    @ObservedObject var player: PlayerState
    @ObservedObject var saved: SavedStore

    var body: some View {
        List {
            ForEach(saved.items) { item in
                NavigationLink(value: item) { SavedRow(item: item, onPlay: { play(item) }, onQueue: { queue(item) }, onUnsave: { unsave(item) }) }
                    .contextMenu {
                        Button { play(item) } label: { Label("Play", systemImage: "play.fill") }
                        Button { queue(item) } label: { Label("Add to Queue", systemImage: "text.badge.plus") }
                        if let url = RowActions.youtubeURL(videoId: item.videoId) {
                            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                        }
                        Button(role: .destructive) { unsave(item) } label: {
                            Label("Remove from Saved", systemImage: "bookmark.slash")
                        }
                    }
            }
            .onDelete { saved.remove(at: $0) }
        }
        .listStyle(.plain)
        .navigationTitle("Saved")
        .navigationDestination(for: SavedItem.self) { DetailView(videoId: $0.videoId, player: player, preview: DetailPreview($0)) }
        .overlay {
            if saved.items.isEmpty {
                ContentUnavailableView("Nothing Saved", systemImage: "bookmark",
                                       description: Text("Tap the bookmark on any video to save it for later"))
            }
        }
    }

    private func play(_ item: SavedItem) {
        Task { await Playback.run(videoId: item.videoId, action: .play, player: player) }
    }

    private func queue(_ item: SavedItem) {
        Playback.perform(QueueItem(pending: item), action: .queue, player: player)
    }

    private func unsave(_ item: SavedItem) {
        Haptics.tap()
        saved.remove(videoId: item.videoId)
    }
}

/// One saved video: art, title, channel, and the row's play / bookmark / queue
/// controls. Renders only; the actions are injected.
struct SavedRow: View {
    let item: SavedItem
    let onPlay: () -> Void
    let onQueue: () -> Void
    let onUnsave: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var m: RowMetrics { RowMetrics.forSizeClass(sizeClass) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    AsyncImage(url: URL(string: item.thumbnail)) { $0.resizable().scaledToFill() } placeholder: { Color.gray }
                        .frame(width: m.thumbWidth, height: m.thumbHeight).clipped().cornerRadius(6)
                    ThumbnailBadge(status: .video, duration: item.duration)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.artist).font(m.metaFont).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    if m.titleBesideArt {
                        Text(item.title).font(m.titleFont).lineLimit(2)
                    }
                }
                Spacer()
                RowPlayButtons(onPlay: onPlay, onQueue: onQueue, isSaved: true, onToggleSave: onUnsave)
            }
            if !m.titleBesideArt {
                Text(item.title).font(m.titleFont).lineLimit(3)
            }
        }
        .padding(.vertical, m.rowPadding)
    }
}
