import Testing
import Foundation
@testable import pipe

/// What an HTTP answer says about a stored stream URL.
struct StreamProbeTests {
    @Test func successMeansAlive() {
        #expect(StreamProbe.verdict(status: 200) == true)
        #expect(StreamProbe.verdict(status: 206) == true)
    }

    @Test func clientRefusalMeansDead() {
        #expect(StreamProbe.verdict(status: 403) == false)
        #expect(StreamProbe.verdict(status: 404) == false)
        #expect(StreamProbe.verdict(status: 410) == false)
    }

    @Test func serverTroubleAndRateLimitingAreUnknown() {
        // Re-resolving into the same trouble would gain nothing; keep the URL.
        #expect(StreamProbe.verdict(status: 429) == nil)
        #expect(StreamProbe.verdict(status: 500) == nil)
        #expect(StreamProbe.verdict(status: 503) == nil)
        #expect(StreamProbe.verdict(status: nil) == nil)
    }

    @Test func probesTheHLSMasterWhenOfferedElseTheDirectStream() {
        var item = QueueItem(videoId: "v", title: "", artist: "", thumbnail: "", url: "https://d/v.mp4", audioUrl: "https://d/a.m4a", duration: 1, uploadedDate: nil)
        #expect(item.probeURL(videoMode: false)?.absoluteString == "https://d/a.m4a")
        #expect(item.probeURL(videoMode: true)?.absoluteString == "https://d/v.mp4")
        item.hlsUrl = "https://m/master.m3u8"
        #expect(item.probeURL(videoMode: false)?.absoluteString == "https://m/master.m3u8")
    }

    @Test func liveProbeReportsStatusesThroughASession() async {
        let alive = StreamProbe(session: RangeServingURLProtocol.makeSession(serving: Data("x".utf8), status: 206))
        #expect(await alive.isAlive(URL(string: "https://m/master.m3u8")!) == true)
        let dead = StreamProbe(session: RangeServingURLProtocol.makeSession(serving: Data(), status: 403))
        #expect(await dead.isAlive(URL(string: "https://m/master.m3u8")!) == false)
    }
}
