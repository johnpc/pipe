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
        #expect(SavedItem(related) == SavedItem(videoId: "a", title: "A", artist: "Chan", thumbnail: "ta", duration: 90))
        let anonymous = RelatedStream(url: "/watch?v=a", title: "A", thumbnail: "ta", duration: 90, uploaderName: nil, uploadedDate: nil, uploaded: nil)
        #expect(SavedItem(anonymous).artist == "")
        let search = SearchItem(url: "/watch?v=b", type: "stream", title: "B", thumbnail: "tb", uploaderName: "Up", uploaderUrl: nil, duration: nil, name: nil, uploadedDate: nil, verified: nil, subscribers: nil, videos: nil)
        #expect(SavedItem(search) == SavedItem(videoId: "b", title: "B", artist: "Up", thumbnail: "tb", duration: 0))
        let preview = DetailPreview(title: "C", uploader: "U", thumbnail: "tc", duration: 30, uploadedDate: nil)
        #expect(SavedItem(videoId: "c", preview: preview) == SavedItem(videoId: "c", title: "C", artist: "U", thumbnail: "tc", duration: 30))
        let stream = StreamResponse(title: "D", description: nil, uploader: "V", uploaderUrl: nil, duration: 45, hls: nil, audioStreams: [], videoStreams: [], thumbnailUrl: "td", uploadDate: nil, chapters: nil, relatedStreams: nil)
        #expect(SavedItem(videoId: "d", stream: stream) == SavedItem(videoId: "d", title: "D", artist: "V", thumbnail: "td", duration: 45))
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
}
