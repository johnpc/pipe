import SwiftUI

/// Toolbar bookmark for a video's detail page: saves it for later, or removes
/// it from Saved. `item` is whatever the page knows right now — the row's
/// preview while the stream loads, the stream itself once it has — so saving
/// works before the details arrive. Hidden when the page knows nothing yet
/// (a deep link with no row behind it, before its load).
struct DetailSaveButton: View {
    let item: SavedItem?
    @ObservedObject var saved: SavedStore

    var body: some View {
        if let item {
            let isSaved = saved.isSaved(item.videoId)
            Button { toggle(item) } label: {
                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
            }
            .accessibilityIdentifier("detailSaveButton")
            .accessibilityLabel(isSaved ? "Remove from Saved" : "Save for Later")
        }
    }

    private func toggle(_ item: SavedItem) {
        Haptics.tap()
        let nowSaved = saved.toggle(item)
        ToastManager.shared.showSuccess(nowSaved ? "Saved for Later" : "Removed from Saved")
    }
}
