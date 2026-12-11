import Foundation
import Combine

/// Persisted "Save for later" list, mirroring the FollowingStore pattern with an
/// injectable UserDefaults so it's testable in isolation.
class SavedStore: ObservableObject {
    /// Shared instance for the views (mirrors SavedPlaylistsStore.shared). Tests
    /// construct their own with an injected UserDefaults for isolation.
    static let shared = SavedStore()

    @Published var items: [SavedItem] = []
    private let key = "savedItems"
    private let defaults: UserDefaults
    /// Videos whose upload date was already looked up this launch, so one with
    /// no date (a livestream) isn't refetched on every visit to the tab.
    private var datesTried: Set<String> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    nonisolated deinit {}

    func load() {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SavedItem].self, from: data) {
            items = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }

    func isSaved(_ videoId: String) -> Bool {
        items.contains { $0.videoId == videoId }
    }

    /// Save a video (no-op if already saved), newest at the front.
    func add(_ item: SavedItem) {
        guard !isSaved(item.videoId) else { return }
        items.insert(item, at: 0)
        save()
    }

    func remove(videoId: String) {
        items.removeAll { $0.videoId == videoId }
        save()
    }

    func remove(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where index < items.count {
            items.remove(at: index)
        }
        save()
    }

    /// Fill in upload dates for items saved before `SavedItem` carried one, one
    /// lookup per video per launch. `fetch` returns the video's upload date.
    func backfillDates(fetch: (String) async throws -> String? = { try await PipedAPI.streams($0).uploadDate }) async {
        for item in items where item.uploadedDate == nil && !datesTried.contains(item.videoId) {
            datesTried.insert(item.videoId)
            guard let date = try? await fetch(item.videoId),
                  let index = items.firstIndex(where: { $0.videoId == item.videoId }) else { continue }
            items[index].uploadedDate = date
            save()
        }
    }

    /// Toggle saved state; returns the new state (true = now saved).
    @discardableResult
    func toggle(_ item: SavedItem) -> Bool {
        if isSaved(item.videoId) {
            remove(videoId: item.videoId)
            return false
        }
        add(item)
        return true
    }
}
