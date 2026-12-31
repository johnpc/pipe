import Testing
import Foundation
@testable import pipe

struct NextItemPrefetchPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func item(_ id: String, resolvedAt: Date?, attempt: ResolveAttempt = .none) -> QueueItem {
        var item = QueueItem(videoId: id, title: id, artist: "", thumbnail: "", url: "u", audioUrl: "", duration: 100, uploadedDate: nil, resolvedAt: resolvedAt)
        item.resolveAttempt = attempt
        return item
    }

    private func action(_ queue: [QueueItem], index: Int = 0, time: Double = 950, duration: Double = 1000,
                        local: Set<String> = []) -> NextItemPrefetchPolicy.Action? {
        NextItemPrefetchPolicy.action(queue: queue, currentIndex: index, currentTime: time, duration: duration,
                                      now: now, isLocal: { local.contains($0) })
    }

    @Test func staleNextItemNearTheEndIsResolved() {
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: nil)]
        #expect(action(q) == .resolve(q[1]))
    }

    @Test func notDueUntilWithinLeadTime() {
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: nil)]
        #expect(action(q, time: 1000 - NextItemPrefetchPolicy.leadTime - 1) == nil)
        #expect(action(q, time: 1000 - NextItemPrefetchPolicy.leadTime) == .resolve(q[1]))
    }

    @Test func freshNextItemIsVerifiedNotRefetched() {
        // Young by its timestamp, but a URL can be dead long before it is old:
        // ask the server once instead of trusting the clock.
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: now)]
        #expect(action(q) == .verify(q[1]))
    }

    @Test func aVerifiedItemIsLeftAlone() {
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: now, attempt: .verified)]
        #expect(action(q) == nil)
    }

    @Test func urlThatExpiresBeforeItPlaysCountsAsStale() {
        // Resolved just under the max age ago: fresh now, stale 50s from now
        // when the current item ends.
        let resolved = now.addingTimeInterval(-StreamFreshness.maxAge + 10)
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: resolved)]
        #expect(action(q) == .resolve(q[1]))
    }

    @Test func nothingToPrefetchAtTheEndOfTheQueue() {
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: nil)]
        #expect(action(q, index: 1) == nil)
        #expect(action(q, index: -1) == nil)
    }

    @Test func unknownDurationNeverPrefetches() {
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: nil)]
        #expect(action(q, duration: 0) == nil)
    }

    @Test func inFlightAndLocalItemsAreSkipped() {
        let q = [item("a", resolvedAt: now), item("b", resolvedAt: nil, attempt: .inFlight)]
        #expect(action(q) == nil)
        #expect(action([item("a", resolvedAt: now), item("b", resolvedAt: nil)], local: ["b"]) == nil)
    }

    @Test func aFailedFetchGetsOneRetryCloserToTheEnd() {
        let once = [item("a", resolvedAt: now), item("b", resolvedAt: nil, attempt: .failed(attempts: 1))]
        #expect(action(once, time: 1000 - NextItemPrefetchPolicy.leadTime) == nil)        // parked for now
        #expect(action(once, time: 1000 - NextItemPrefetchPolicy.leadTime / 2) == .resolve(once[1]))
        let twice = [item("a", resolvedAt: now), item("b", resolvedAt: nil, attempt: .failed(attempts: 2))]
        #expect(action(twice, time: 999) == nil)  // the hand-off's own refresh is the last resort
    }
}
