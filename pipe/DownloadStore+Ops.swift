import Foundation

/// Download/remove operations for DownloadStore, split out to keep files small.
extension DownloadStore {

    /// Download a video's media to disk and record it. No-op if already saved or
    /// in progress, or if there is nothing AVFoundation could play
    /// (`DownloadLogic.source` returned nil). The file takes the source's
    /// extension: AVFoundation opens a local file by its extension, not its bytes.
    func download(videoId: String, title: String, artist: String, thumbnail: String,
                  duration: Int, source: DownloadSource?) async {
        guard state(for: videoId) == .none, let source, let remote = URL(string: source.url) else { return }

        downloading[videoId] = 0
        defer { downloading[videoId] = nil }

        let fileName = DownloadLogic.fileName(for: videoId, ext: source.ext)
        let dest = directory.appendingPathComponent(fileName)
        do {
            try await downloader(remote, dest) { [weak self] fraction in
                // Delivered on the main actor by the downloader; set directly so
                // ordering vs the defer's clear is deterministic.
                MainActor.assumeIsolated { if self?.downloading[videoId] != nil { self?.downloading[videoId] = fraction } }
            }
            let item = DownloadedItem(videoId: videoId, title: title, artist: artist,
                                      thumbnail: thumbnail, duration: duration, fileName: fileName)
            items.insert(item, at: 0)
            persist()
        } catch {
            // Leave nothing recorded on failure.
        }
    }

    func remove(videoId: String) {
        guard let item = items.first(where: { $0.videoId == videoId }) else { return }
        try? FileManager.default.removeItem(at: localURL(for: item))
        items.removeAll { $0.videoId == videoId }
        persist()
    }

    func remove(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where index < items.count {
            remove(videoId: items[index].videoId)
        }
    }

    /// Total bytes used by downloaded media files on disk.
    func totalStorageBytes() -> Int64 {
        items.reduce(0) { sum, item in
            let path = localURL(for: item).path
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
            return sum + (size ?? 0)
        }
    }
}
