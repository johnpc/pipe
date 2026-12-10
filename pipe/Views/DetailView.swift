import SwiftUI

/// A video's detail page: description, chapters, related videos, and comments —
/// browsable WITHOUT starting playback. Reached by tapping a video row in
/// Search, Feed, Recents, Trending, Channel, and Playlist lists. `preview` is
/// what that row already knew, so an unaired premiere or an unavailable video
/// still gets a page with its title and thumbnail (see `DetailState`).
struct DetailView: View {
    let videoId: String
    @ObservedObject var player: PlayerState
    var preview: DetailPreview? = nil
    @ObservedObject var saved: SavedStore = .shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var state: DetailState = .loading
    /// The row's preview, or what the instance told us about an unaired premiere.
    @State private var shownPreview: DetailPreview? = nil

    var body: some View {
        Group {
            if showsPage { page } else { placeholder }
        }
        .navigationDestination(for: RelatedStream.self) { DetailView(videoId: $0.videoId, player: player, preview: DetailPreview($0)) }
        .navigationTitle("Details")
        // On a wide screen the item title is the page heading; keep the bar title small.
        .navigationBarTitleDisplayMode(sizeClass == .regular ? .inline : .automatic)
        .toolbar {
            DetailSaveButton(item: savable, saved: saved)
            // A live stream has no file to download (its payload is HLS-only).
            if case .loaded(let s) = state, s.livestream != true, let downloads = player.downloads {
                DownloadButton(videoId: videoId, stream: s, downloads: downloads)
            }
            if let url = RowActions.youtubeURL(videoId: videoId) {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityIdentifier("shareButton")
            }
        }
        .environment(\.openURL, OpenURLAction { url in handleLink(url) })
        .task { await load() }
    }

    /// The scrolling page is one view across loading → loaded, so the comments
    /// section beneath it (its own fast endpoint) is fetched once and never
    /// flickers while the slow stream extraction finishes above it.
    private var showsPage: Bool {
        switch state {
        case .loaded: return true
        case .loading: return preview != nil
        default: return false
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if case .loaded(let s) = state {
                    DetailContent(videoId: videoId, stream: s, player: player)
                } else if let preview {
                    DetailLoadingHeader(videoId: videoId, preview: preview, player: player)
                }
                Text("Comments").font(.headline)
                CommentsList(videoId: videoId)
                    .frame(minHeight: 320)
                    .accessibilityIdentifier("detailComments")
            }
            .padding()
            .frame(maxWidth: RowMetrics.readableWidth).frame(maxWidth: .infinity)  // centered on wide screens
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        switch state {
        case .failed:
            RetryView { Task { await load() } }
        case .upcoming(let start, let message):
            UpcomingDetailView(preview: shownPreview ?? preview, start: start, message: message) { Task { await load() } }
        case .unavailable(let message):
            UnavailableDetailView(preview: shownPreview ?? preview, message: message, videoId: videoId)
        default:
            ProgressView().padding()  // a deep link with no row behind it, before its load
        }
    }

    /// What the bookmark saves: the loaded stream, else the row's preview.
    private var savable: SavedItem? {
        if case .loaded(let s) = state { return SavedItem(videoId: videoId, stream: s) }
        return (shownPreview ?? preview).map { SavedItem(videoId: videoId, preview: $0) }
    }

    /// Intercept pipe-seek:// links from the description to seek the player.
    private func handleLink(_ url: URL) -> OpenURLAction.Result {
        guard let secs = DescriptionLinks.seekSeconds(from: url) else { return .systemAction }
        player.seek(to: secs)
        return .handled
    }

    private func load() async {
        state = .loading
        let result: Result<StreamResponse, Error>
        do { result = .success(try await PipedAPI.streams(videoId)) } catch {
            result = .failure(error)
            shownPreview = DetailLoadLogic.preview(for: error, fallback: preview)
        }
        state = DetailLoadLogic.state(result, preview: preview)
    }
}
