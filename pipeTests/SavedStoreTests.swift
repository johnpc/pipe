import Testing
import Foundation
@testable import pipe

@MainActor
struct SavedStoreTests {

    private func makeStore() -> SavedStore {
        SavedStore(defaults: UserDefaults(suiteName: "saved-\(UUID().uuidString)")!)
    }

    private func item(_ id: String) -> SavedItem {
        SavedItem(videoId: id, title: "T-\(id)", artist: "A", thumbnail: "t", duration: 10)
    }

    @Test func addInsertsAtFront() {
        let store = makeStore()
        store.add(item("a"))
        store.add(item("b"))
        #expect(store.items.map(\.videoId) == ["b", "a"])
    }

    @Test func addIsIdempotent() {
        let store = makeStore()
        store.add(item("a"))
        store.add(item("a"))
        #expect(store.items.count == 1)
    }

    @Test func isSavedReflectsState() {
        let store = makeStore()
        #expect(store.isSaved("a") == false)
        store.add(item("a"))
        #expect(store.isSaved("a") == true)
    }

    @Test func removeDeletes() {
        let store = makeStore()
        store.add(item("a"))
        store.add(item("b"))
        store.remove(videoId: "a")
        #expect(store.items.map(\.videoId) == ["b"])
    }

    @Test func removeAtOffsets() {
        let store = makeStore()
        store.add(item("a")); store.add(item("b")); store.add(item("c")) // [c,b,a]
        store.remove(at: IndexSet([0, 2]))
        #expect(store.items.map(\.videoId) == ["b"])
    }

    @Test func toggleAddsThenRemoves() {
        let store = makeStore()
        let nowSaved = store.toggle(item("a"))
        #expect(nowSaved == true)
        #expect(store.isSaved("a"))
        let nowUnsaved = store.toggle(item("a"))
        #expect(nowUnsaved == false)
        #expect(store.isSaved("a") == false)
    }

    @Test func persistsAcrossInstances() {
        let suite = UserDefaults(suiteName: "saved-persist-\(UUID().uuidString)")!
        SavedStore(defaults: suite).add(item("x"))
        #expect(SavedStore(defaults: suite).items.map(\.videoId) == ["x"])
    }

    @Test func savedItemsComeFromEveryRowShape() {
        let related = RelatedStream(url: "/watch?v=a", title: "A", thumbnail: "ta", duration: 90, uploaderName: "Chan", uploadedDate: "1 day ago", uploaded: nil)
        #expect(SavedItem(related) == SavedItem(videoId: "a", title: "A", artist: "Chan", thumbnail: "ta", duration: 90, uploadedDate: "1 day ago"))
        let anonymous = RelatedStream(url: "/watch?v=a", title: "A", thumbnail: "ta", duration: 90, uploaderName: nil, uploadedDate: nil, uploaded: nil)
        #expect(SavedItem(anonymous).artist == "")
        let search = SearchItem(url: "/watch?v=b", type: "stream", title: "B", thumbnail: "tb", uploaderName: "Up", uploaderUrl: nil, duration: nil, name: nil, uploadedDate: nil, verified: nil, subscribers: nil, videos: nil)
        #expect(SavedItem(search) == SavedItem(videoId: "b", title: "B", artist: "Up", thumbnail: "tb", duration: 0))
        let preview = DetailPreview(title: "C", uploader: "U", thumbnail: "tc", duration: 30, uploadedDate: nil)
        #expect(SavedItem(videoId: "c", preview: preview) == SavedItem(videoId: "c", title: "C", artist: "U", thumbnail: "tc", duration: 30))
        let stream = StreamResponse(title: "D", description: nil, uploader: "V", uploaderUrl: nil, duration: 45, hls: nil, audioStreams: [], videoStreams: [], thumbnailUrl: "td", uploadDate: "2026-06-27T09:00:05-07:00", chapters: nil, relatedStreams: nil)
        #expect(SavedItem(videoId: "d", stream: stream) == SavedItem(videoId: "d", title: "D", artist: "V", thumbnail: "td", duration: 45, uploadedDate: "2026-06-27T09:00:05-07:00"))
    }

    @Test func sharedInstanceIsOneObject() {
        #expect(SavedStore.shared === SavedStore.shared)
    }

    @Test func savedItemRoundTrips() throws {
        let i = item("a")
        let data = try JSONEncoder().encode(i)
        let decoded = try JSONDecoder().decode(SavedItem.self, from: data)
        #expect(decoded == i)
        #expect(decoded.id == "a")
    }

    // MARK: - Upload date

    /// A feed row's relative date would go stale in a saved list; the absolute
    /// `uploaded` epoch (ms) is stored instead whenever it is real.
    @Test func stableDatePrefersTheEpoch() {
        #expect(SavedItem.stableDate("3 weeks ago", uploaded: 1_700_000_000_000) == "2023-11-14T22:13:20Z")
        #expect(SavedItem.stableDate("3 weeks ago", uploaded: nil) == "3 weeks ago")
        #expect(SavedItem.stableDate("3 weeks ago", uploaded: -1) == "3 weeks ago")
        #expect(SavedItem.stableDate(nil, uploaded: 0) == nil)
        let related = RelatedStream(url: "/watch?v=a", title: "A", thumbnail: "ta", duration: 90, uploaderName: "Chan", uploadedDate: "1 day ago", uploaded: 1_700_000_000_000, isShort: true)
        #expect(SavedItem(related).uploadedDate == "2023-11-14T22:13:20Z")
        #expect(SavedItem(related).isShort == true)
    }

    /// Saved renders the feed's row, so it projects back into the feed's model.
    @Test func projectsIntoTheFeedRowModel() {
        let item = SavedItem(videoId: "a", title: "A", artist: "Chan", thumbnail: "ta", duration: 90, uploadedDate: "2023-11-14T22:13:20Z", isShort: false)
        let v = item.asRelatedStream
        #expect(v.videoId == "a" && v.title == "A" && v.uploaderName == "Chan" && v.thumbnail == "ta")
        #expect(v.duration == 90 && v.uploadedDate == "2023-11-14T22:13:20Z" && v.isShort == false)
        #expect(SavedItem(videoId: "b", title: "B", artist: "", thumbnail: "", duration: 1).asRelatedStream.uploaderName == nil)
        #expect(SavedItem(v) == item)
    }

    /// Items persisted before the date existed still load, with no date.
    @Test func decodesLegacyItemsWithoutADate() throws {
        let legacy = Data(#"[{"videoId":"x","title":"T","artist":"A","thumbnail":"t","duration":10}]"#.utf8)
        let suite = UserDefaults(suiteName: "saved-legacy-\(UUID().uuidString)")!
        suite.set(legacy, forKey: "savedItems")
        let store = SavedStore(defaults: suite)
        #expect(store.items.map(\.videoId) == ["x"])
        #expect(store.items.first?.uploadedDate == nil)
    }

    /// Missing dates are looked up once per launch and persisted; items that
    /// already have one, and failed lookups, are left alone.
    @Test func backfillsMissingDatesOncePerLaunch() async {
        let suite = UserDefaults(suiteName: "saved-backfill-\(UUID().uuidString)")!
        let store = SavedStore(defaults: suite)
        store.add(item("old"))
        store.add(item("gone"))
        store.add(SavedItem(videoId: "new", title: "N", artist: "A", thumbnail: "t", duration: 10, uploadedDate: "kept"))
        var asked: [String] = []
        let fetch: (String) async throws -> String? = { id in
            asked.append(id)
            if id == "gone" { throw URLError(.badServerResponse) }
            return "2026-01-0\(asked.count)T00:00:00Z"
        }
        await store.backfillDates(fetch: fetch)
        #expect(Set(asked) == ["old", "gone"])
        #expect(store.items.first { $0.videoId == "new" }?.uploadedDate == "kept")
        #expect(store.items.first { $0.videoId == "gone" }?.uploadedDate == nil)
        #expect(SavedStore(defaults: suite).items.first { $0.videoId == "old" }?.uploadedDate?.hasPrefix("2026-01-0") == true)
        await store.backfillDates(fetch: fetch)
        #expect(asked.count == 2)
    }
}
