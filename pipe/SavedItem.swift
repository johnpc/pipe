import Foundation

/// A saved item ("Save for later"): enough metadata to render the same row the
/// feed shows (art, channel, title, upload date, status) and to play it.
struct SavedItem: Codable, Identifiable, Hashable {
    var id: String { videoId }
    let videoId: String
    let title: String
    let artist: String
    let thumbnail: String
    let duration: Int
    /// When the video was published, in a form `UploadDateFormat` reads. Stored
    /// absolute where the source allows (see `stableDate`) so "3 weeks ago"
    /// stays true months later. nil for items saved before this field existed;
    /// `SavedStore.backfillDates` fills those in.
    var uploadedDate: String? = nil
    /// See `RelatedStream.isShort`.
    var isShort: Bool? = nil

    /// The feed row's model for this item, so Saved renders the exact row the
    /// feed does.
    var asRelatedStream: RelatedStream {
        RelatedStream(url: "/watch?v=\(videoId)", title: title, thumbnail: thumbnail, duration: duration,
                      uploaderName: artist.isEmpty ? nil : artist, uploadedDate: uploadedDate, uploaded: nil, isShort: isShort)
    }

    /// Piped feed/channel rows send a relative `uploadedDate` ("3 weeks ago")
    /// that would go stale in a saved list, plus the absolute `uploaded` epoch
    /// (ms). Prefer the epoch, as ISO8601, whenever it is real.
    static func stableDate(_ raw: String?, uploaded: Int64?) -> String? {
        guard let uploaded, uploaded > 0 else { return raw }
        return iso.string(from: Date(timeIntervalSince1970: TimeInterval(uploaded) / 1000))
    }

    private static let iso = ISO8601DateFormatter()
}

extension SavedItem {
    /// What a feed / channel / playlist / related row knows about its video.
    init(_ v: RelatedStream) {
        self.init(videoId: v.videoId, title: v.title, artist: v.uploaderName ?? "", thumbnail: v.thumbnail, duration: v.duration,
                  uploadedDate: Self.stableDate(v.uploadedDate, uploaded: v.uploaded), isShort: v.isShort)
    }
    /// What a search result row knows about its video.
    init(_ item: SearchItem) {
        self.init(videoId: item.videoId, title: item.displayTitle, artist: item.displayUploader,
                  thumbnail: item.displayThumbnail, duration: item.duration ?? 0, uploadedDate: item.uploadedDate, isShort: item.isShort)
    }
    /// What a detail page knows before its stream has loaded.
    init(videoId: String, preview: DetailPreview) {
        self.init(videoId: videoId, title: preview.title, artist: preview.uploader, thumbnail: preview.thumbnail,
                  duration: preview.duration, uploadedDate: preview.uploadedDate, isShort: preview.isShort)
    }
    /// What a detail page knows once its stream has loaded.
    init(videoId: String, stream: StreamResponse) {
        self.init(videoId: videoId, title: stream.title, artist: stream.uploader, thumbnail: stream.thumbnailUrl,
                  duration: stream.duration, uploadedDate: stream.uploadDate)
    }
}
