import Testing
import Foundation
@testable import pipe

/// The prefetch's liveness check on a fresh-looking next item: alive → left
/// alone; refused → re-resolved while the current item still plays, so the
/// hand-off never discovers a dead URL in the background.
@MainActor
struct PlayerPrefetchVerifyTests {
    final class StubProbe: StreamProbing {
        var answer: Bool?
        var asked: [URL] = []
        init(_ answer: Bool?) { self.answer = answer }
        func isAlive(_ url: URL) async -> Bool? { asked.append(url); return answer }
    }

    /// Counts fetches per video: the first item's `bad://` player fails on its
    /// own and re-resolves through the same stub, so only "next" is judged.
    final class StubResolver: StreamResolving {
        var fresh: QueueItem?
        var calls: [String] = []
        var nextCalls: Int { calls.filter { $0 == "next" }.count }
        func fresh(_ item: QueueItem) async -> QueueItem? {
            calls.append(item.videoId)
            var copy = item
            copy.hlsUrl = "https://m/fresh.m3u8"
            copy.resolvedAt = Date()
            return fresh ?? copy
        }
    }

    private func player(probe: StubProbe, resolver: StubResolver = StubResolver()) -> (PlayerState, RingBufferSink) {
        let buffer = RingBufferSink(capacity: 100)
        let p = isolatedPlayer()
        p.log = PlaybackLog(buffer: buffer)
        p.streamProbe = probe
        p.resolver = resolver
        p.addToQueue(videoId: "now", url: "bad://now", title: "Now", artist: "a", thumbnail: "", duration: 300)
        p.addToQueue(videoId: "next", url: "", hlsUrl: "https://m/old.m3u8", title: "Next", artist: "a", thumbnail: "", duration: 60)
        return (p, buffer)
    }

    private func eventually(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<40 where !condition() {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @Test func aLiveURLIsMarkedVerifiedAndNotFetched() async {
        let probe = StubProbe(true), resolver = StubResolver()
        let (p, buffer) = player(probe: probe, resolver: resolver)
        p.handleProgress(currentTime: 290, itemDuration: 300)
        #expect(p.queue[1].resolution == .resolving)
        await eventually { p.queue[1].resolveAttempt == .verified }
        #expect(probe.asked.map(\.absoluteString) == ["https://m/old.m3u8"])
        #expect(resolver.nextCalls == 0)
        #expect(p.queue[1].hlsUrl == "https://m/old.m3u8")
        #expect(buffer.exportText().contains("[prefetch] verified alive=true"))
        // Later ticks leave a verified item alone.
        p.handleProgress(currentTime: 291, itemDuration: 300)
        #expect(probe.asked.count == 1)
    }

    @Test func aRefusedURLIsReResolvedWhileTheCurrentItemStillPlays() async {
        let probe = StubProbe(false), resolver = StubResolver()
        let (p, buffer) = player(probe: probe, resolver: resolver)
        p.handleProgress(currentTime: 290, itemDuration: 300)
        await eventually { p.queue[1].hlsUrl == "https://m/fresh.m3u8" }
        #expect(resolver.nextCalls == 1)
        #expect(p.queue[1].resolveAttempt == .verified)
        #expect(buffer.exportText().contains("[prefetch] verified alive=false"))
        #expect(buffer.exportText().contains("[prefetch] done"))
    }

    @Test func anUnansweredProbeKeepsTheStoredURL() async {
        let probe = StubProbe(nil), resolver = StubResolver()
        let (p, buffer) = player(probe: probe, resolver: resolver)
        p.handleProgress(currentTime: 290, itemDuration: 300)
        await eventually { p.queue[1].resolveAttempt == .verified }
        #expect(resolver.nextCalls == 0)
        #expect(buffer.exportText().contains("alive=unknown"))
    }

    @Test func anItemThatStartedPlayingMeanwhileIsLeftAlone() {
        let (p, _) = player(probe: StubProbe(false))
        p.currentVideoId = "next"
        p.finishVerify(of: p.queue[1], alive: false)
        #expect(p.queue[1].resolveAttempt == .none)
        #expect(p.queue[1].hlsUrl == "https://m/old.m3u8")
    }

    @Test func aDeadHLSMasterGoesStraightToAFreshURL() {
        // No AVPlayer is built on a master the server refused: the lifecycle
        // takes the load-failure path at once and asks for a new URL.
        let (p, buffer) = player(probe: StubProbe(nil))
        #expect(p.phase == .buffering)
        p.startHLSAudio(p.queue[0], master: URL(string: "https://m/old.m3u8")!, playlist: .dead(status: 403))
        #expect(p.phase == .resolving)
        #expect(p.itemFailureRetries == 1)
        #expect(buffer.exportText().contains("[play] hls master dead status=403"))
    }
}
