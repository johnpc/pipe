import SwiftUI

/// The top of the detail page while its `/streams` call is in flight. A cold
/// extraction on the instance takes 6–12 s; the row already knew the title,
/// channel and art, so show those and the Play / Queue actions at once and let
/// the description, chapters and related videos fill in when the stream lands.
/// (DetailView keeps the comments section beneath, so it loads in parallel.)
struct DetailLoadingHeader: View {
    let videoId: String
    let preview: DetailPreview
    @ObservedObject var player: PlayerState
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(alignment: .top) {
            AsyncImage(url: URL(string: preview.thumbnail)) { $0.resizable().scaledToFill() } placeholder: { Color.gray }
                .frame(width: RowMetrics.headerArt(sizeClass).width, height: RowMetrics.headerArt(sizeClass).height)
                .clipped().cornerRadius(8)
            VStack(alignment: .leading, spacing: 8) {
                Text(preview.title).font(.headline)
                if !preview.uploader.isEmpty {
                    Text(preview.uploader).foregroundStyle(.secondary)
                }
                DetailActionButtons(onPlay: { run(.play) }, onQueue: { run(.queue) })
            }
        }
        HStack(spacing: 8) {
            ProgressView()
            Text("Loading details…").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("detailLoading")
    }

    /// Play / Queue resolve the stream themselves (sharing the instance's cache
    /// with the page's own load), so the viewer never waits on the page first.
    private func run(_ action: Playback.Action) {
        Task { await Playback.run(videoId: videoId, action: action, player: player) }
    }
}

/// The detail header's Play and Queue pills, shared by the loading and loaded
/// states so the controls do not jump when the stream arrives.
struct DetailActionButtons: View {
    let onPlay: () -> Void
    let onQueue: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                Label("Play", systemImage: "play.fill")
                    .font(.subheadline)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.accentColor).foregroundColor(.white).cornerRadius(16)
            }.accessibilityIdentifier("detailPlayButton")
            Button(action: onQueue) {
                Label("Queue", systemImage: "plus")
                    .font(.subheadline)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.secondary.opacity(0.2)).cornerRadius(16)
            }
        }
    }
}
