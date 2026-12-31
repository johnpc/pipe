import Foundation

/// Decides what to do about the *next* queue item's stream URL ahead of time,
/// so the hand-off at end of item needs no network round trip (which, in the
/// background, iOS may suspend before it completes). Pure, for unit testing.
enum NextItemPrefetchPolicy {
    /// How close to the end of the current item (seconds) prefetching starts.
    static let leadTime: Double = 120
    /// Background fetches of one item before the prefetch leaves it to the
    /// hand-off's own refresh: a transient failure gets one more try, halfway
    /// through the lead time.
    static let maxAttempts = 2

    enum Action: Equatable {
        /// The stored URL is stale (or a fetch failed): mint a fresh one.
        case resolve(QueueItem)
        /// The stored URL looks fresh; ask the server whether it still answers.
        case verify(QueueItem)
    }

    /// What the upcoming item needs, or nil when nothing is due: there is no
    /// next item, the current one isn't near its end, the next item is a local
    /// file, a fetch for it is in flight, its URL has already been verified,
    /// or its fetches have failed too often (`maxAttempts`).
    static func action(queue: [QueueItem], currentIndex: Int, currentTime: Double, duration: Double,
                       now: Date, isLocal: (String) -> Bool) -> Action? {
        guard duration > 0, currentIndex >= 0, currentIndex + 1 < queue.count else { return nil }
        let remaining = duration - currentTime
        guard remaining <= leadTime else { return nil }
        let next = queue[currentIndex + 1]
        guard !isLocal(next.videoId) else { return nil }
        switch next.resolveAttempt {
        case .inFlight, .verified:
            return nil
        case let .failed(attempts):
            // Retry once, closer to the end, so a blip at T-2:00 doesn't leave
            // the hand-off fetching in the background.
            return attempts < maxAttempts && remaining <= leadTime / 2 ? .resolve(next) : nil
        case .none:
            // Judge freshness as of when it will actually play, not now, so a
            // URL that expires during these last minutes is still caught.
            let playsAt = now.addingTimeInterval(max(0, remaining))
            let stale = StreamFreshness.needsRefresh(resolvedAt: next.resolvedAt, now: playsAt, isLocal: false)
            return stale ? .resolve(next) : .verify(next)
        }
    }
}
