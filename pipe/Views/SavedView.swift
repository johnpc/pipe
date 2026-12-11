import SwiftUI

/// The Saved tab: videos bookmarked for later, newest first. Each row is the
/// same `LibraryVideoRow` the Feed shows (channel, title, upload date, watched
/// state, play / queue / bookmark, long-press menu); tapping it opens the
/// video's detail page without playing it. The bookmark un-saves.
struct SavedView: View {
    @ObservedObject var player: PlayerState
    @ObservedObject var saved: SavedStore
    @ObservedObject var recents: RecentsStore
    @ObservedObject var downloads: DownloadStore

    var body: some View {
        List {
            ForEach(saved.items) { item in
                NavigationLink(value: item) {
                    LibraryVideoRow(v: item.asRelatedStream, player: player, recents: recents, saved: saved, downloads: downloads)
                }
            }
            .onDelete { saved.remove(at: $0) }
        }
        .listStyle(.plain)
        .navigationTitle("Saved")
        .navigationDestination(for: SavedItem.self) { DetailView(videoId: $0.videoId, player: player, preview: DetailPreview($0)) }
        .task { await saved.backfillDates() }
        .overlay {
            if saved.items.isEmpty {
                ContentUnavailableView("Nothing Saved", systemImage: "bookmark",
                                       description: Text("Tap the bookmark on any video to save it for later"))
            }
        }
    }
}
