import SwiftUI

/// Feed toolbar: sort/filter menu plus links to Trending, Downloads, Recents and
/// Playlists (Saved has its own bottom tab). Extracted
/// as its own ToolbarContent so FeedView stays under the view line limit.
struct FeedToolbar: ToolbarContent {
    @Binding var sort: FeedSort
    @Binding var hideWatched: Bool

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            FeedSortMenu(sort: $sort, hideWatched: $hideWatched)
            NavigationLink(value: "trending") { Image(systemName: "flame") }
                .accessibilityIdentifier("trendingButton")
            NavigationLink(value: "downloads") { Image(systemName: "arrow.down.circle") }
                .accessibilityIdentifier("downloadsButton")
            NavigationLink(value: "recents") { Image(systemName: "clock") }
                .accessibilityIdentifier("recentsButton")
            NavigationLink(value: "playlists") { Image(systemName: "square.stack") }
                .accessibilityIdentifier("savedPlaylistsButton")
        }
    }
}
