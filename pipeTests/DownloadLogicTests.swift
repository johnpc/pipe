import Testing
import Foundation
@testable import pipe

struct DownloadLogicTests {
    private func audio(_ mime: String, _ url: String, bitrate: Int = 128_000, locale: String? = "en") -> AudioStream {
        AudioStream(url: url, bitrate: bitrate, mimeType: mime, audioTrackLocale: locale, audioTrackType: "ORIGINAL")
    }
    private func video(_ mime: String, _ url: String, videoOnly: Bool) -> VideoStream {
        VideoStream(url: url, quality: "360p", mimeType: mime, videoOnly: videoOnly)
    }

    @Test func fileNameIsSafeAndDeterministic() {
        #expect(DownloadLogic.fileName(for: "abc123", ext: "m4a") == "dl_abc123.m4a")
        #expect(DownloadLogic.fileName(for: "abc123", ext: "mp4") == DownloadLogic.fileName(for: "abc123", ext: "mp4"))
    }

    @Test func fileNameSanitizesUnsafeCharacters() {
        let name = DownloadLogic.fileName(for: "a/b?c=d", ext: "m4a")
        #expect(!name.contains("/"))
        #expect(!name.contains("?"))
        #expect(!name.contains("="))
        #expect(name.hasPrefix("dl_"))
        #expect(name.hasSuffix(".m4a"))
    }

    @Test func prefersTheBestMP4AudioTrackAsM4A() {
        let source = DownloadLogic.source(
            audio: [audio("audio/mp4", "https://x/low", bitrate: 64_000), audio("audio/mp4", "https://x/high", bitrate: 128_000)],
            video: [video("video/mp4", "https://x/muxed", videoOnly: false)], language: "en")
        #expect(source == DownloadSource(url: "https://x/high", ext: "m4a"))
    }

    @Test func honorsThePreferredLanguage() {
        let source = DownloadLogic.source(
            audio: [audio("audio/mp4", "https://x/en", locale: "en"), audio("audio/mp4", "https://x/es", locale: "es")],
            video: [], language: "es")
        #expect(source?.url == "https://x/es")
    }

    @Test func skipsWebMAudioForTheMuxedMP4Video() {
        // WebM/Opus is the better bitrate here, but AVFoundation cannot play it from disk.
        let source = DownloadLogic.source(
            audio: [audio("audio/webm; codecs=\"opus\"", "https://x/opus", bitrate: 160_000)],
            video: [video("video/mp4", "https://x/video-only", videoOnly: true), video("video/mp4", "https://x/muxed", videoOnly: false)],
            language: "en")
        #expect(source == DownloadSource(url: "https://x/muxed", ext: "mp4"))
    }

    @Test func refusesWhenOnlyWebMIsOffered() {
        let source = DownloadLogic.source(
            audio: [audio("audio/webm", "https://x/opus")],
            video: [video("video/webm", "https://x/vp9", videoOnly: false), video("video/mp4", "https://x/video-only", videoOnly: true)],
            language: "en")
        #expect(source == nil)
    }

    @Test func refusesWithNoStreamsAtAll() {
        #expect(DownloadLogic.source(audio: [], video: [], language: "en") == nil)
    }

    @Test func mimeCheckAcceptsPipedSpellings() {
        #expect(DownloadLogic.isMP4("audio/mp4"))
        #expect(DownloadLogic.isMP4("audio/m4a"))
        #expect(DownloadLogic.isMP4("video/mp4; codecs=\"avc1\""))
        #expect(!DownloadLogic.isMP4("audio/webm"))
    }

    @Test func downloadedItemRoundTrips() throws {
        let item = DownloadedItem(videoId: "v", title: "T", artist: "A", thumbnail: "th", duration: 42, fileName: "dl_v.m4a")
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(DownloadedItem.self, from: data)
        #expect(decoded == item)
        #expect(decoded.id == "v")
    }
}
