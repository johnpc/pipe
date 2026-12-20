import Foundation

/// Metadata for a downloaded item (the file lives on disk; this is persisted).
struct DownloadedItem: Codable, Identifiable, Equatable {
    var id: String { videoId }
    let videoId: String
    let title: String
    let artist: String
    let thumbnail: String
    let duration: Int
    /// File name (not full path) of the downloaded media within the downloads dir.
    let fileName: String
}

/// What a download fetches, and the extension it must be saved under.
struct DownloadSource: Equatable {
    let url: String
    let ext: String
}

/// Pure download helpers so path/state logic is unit-testable without disk.
enum DownloadLogic {
    /// Deterministic on-disk file name for a video's downloaded media.
    /// Sanitizes the id so it's always a safe single path component.
    static func fileName(for videoId: String, ext: String) -> String {
        let safe = videoId.unicodeScalars.map { scalar -> Character in
            let c = Character(scalar)
            return (c.isLetter || c.isNumber || c == "-" || c == "_") ? c : "_"
        }
        return "dl_\(String(safe)).\(ext)"
    }

    /// The track to download for offline play, chosen by container.
    ///
    /// AVFoundation judges a *local* file's container by its path extension —
    /// a stream is sniffed from its Content-Type, a file is not — so a
    /// WebM/Opus payload saved as `.mp4` fails with "Cannot Open", and so would
    /// an MP4 saved with no extension. The source is therefore chosen by mime
    /// type and the extension follows it: the best MP4/M4A audio track in the
    /// preferred language (smaller than video), else the muxed MP4 video, else
    /// nothing. WebM is refused outright: AVFoundation cannot play it under
    /// any extension, so downloading it would only store an unplayable file.
    static func source(audio: [AudioStream], video: [VideoStream], language: String = pipedAudioLanguage) -> DownloadSource? {
        let best = AudioLanguageLogic.bestURL(from: audio.filter { isMP4($0.mimeType) }, preferred: language)
        if !best.isEmpty { return DownloadSource(url: best, ext: "m4a") }
        if let muxed = video.first(where: { isMP4($0.mimeType) && $0.videoOnly == false && !$0.url.isEmpty }) {
            return DownloadSource(url: muxed.url, ext: "mp4")
        }
        return nil
    }

    static func source(from stream: StreamResponse, language: String = pipedAudioLanguage) -> DownloadSource? {
        source(audio: stream.audioStreams, video: stream.videoStreams, language: language)
    }

    /// Piped reports `audio/mp4`, `video/mp4`, and occasionally `audio/m4a`.
    static func isMP4(_ mimeType: String) -> Bool {
        mimeType.contains("mp4") || mimeType.contains("m4a")
    }
}
