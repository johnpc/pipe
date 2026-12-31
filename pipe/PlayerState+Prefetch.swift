import Foundation

/// Make the next item's stream URL ready shortly before the current one ends,
/// so the end-of-item hand-off plays at once instead of waiting on a fetch.
/// Driven from the periodic progress tick. A stale URL is re-resolved; a
/// fresh-looking one is probed, and re-resolved if the server refuses it —
/// a URL can be dead long before it is old (see `StreamProbe`). (A fetch at
/// the hand-off itself was often suspended by iOS in the background — +Hold
/// is the safety net for that.) Progress is recorded on the item itself
/// (`QueueItem.resolveAttempt`).
extension PlayerState {
    func prefetchNextIfNeeded(at time: Double) {
        let action = NextItemPrefetchPolicy.action(
            queue: queue, currentIndex: currentIndex, currentTime: time, duration: duration,
            now: Date(), isLocal: { [downloads] in downloads?.localURLString(for: $0) != nil })
        switch action {
        case let .resolve(next): resolveNext(next)
        case let .verify(next): verifyNext(next)
        case nil: break
        }
    }

    /// Mint fresh URLs for the upcoming item.
    func resolveNext(_ next: QueueItem) {
        setResolveAttempt(.inFlight, for: next.videoId)
        log.event("prefetch", "start", fields: ["videoId": next.videoId, "attempt": String(next.failedResolves + 1)])
        let resolver = self.resolver
        Task { [weak self] in
            let refreshed = await resolver.fresh(next)
            await MainActor.run { self?.finishPrefetch(of: next.videoId, with: refreshed, after: next.failedResolves) }
        }
    }

    /// Ask the server whether the stored URL still answers; re-resolve if not.
    /// An unanswerable probe (offline, timeout) keeps the stored URL.
    func verifyNext(_ next: QueueItem) {
        guard let url = next.probeURL(videoMode: videoMode) else { resolveNext(next); return }
        setResolveAttempt(.inFlight, for: next.videoId)
        let probe = self.streamProbe
        Task { [weak self] in
            let alive = await probe.isAlive(url)
            await MainActor.run { self?.finishVerify(of: next, alive: alive) }
        }
    }

    func finishVerify(of next: QueueItem, alive: Bool?) {
        guard currentVideoId != next.videoId else { setResolveAttempt(.none, for: next.videoId); return }
        log.event("prefetch", "verified", fields: ["videoId": next.videoId, "alive": alive.map(String.init) ?? "unknown"])
        if alive == false {
            setResolveAttempt(.none, for: next.videoId)
            resolveNext(next)
        } else {
            setResolveAttempt(.verified, for: next.videoId)
        }
    }

    /// Store the fresh URLs unless the item started playing meanwhile (its own
    /// load path resolved it). A failure parks the item as `.failed` so the tick
    /// doesn't hammer the instance (the policy allows one retry, then the
    /// hand-off's own refresh is the fallback).
    func finishPrefetch(of videoId: String, with refreshed: QueueItem?, after failures: Int = 0) {
        guard let refreshed else {
            log.event("prefetch", "failed", fields: ["videoId": videoId, "attempt": String(failures + 1)])
            setResolveAttempt(.failed(attempts: failures + 1), for: videoId)
            return
        }
        guard currentVideoId != videoId else {
            setResolveAttempt(.none, for: videoId)
            return
        }
        updateQueueItem(refreshed)  // a fresh copy carries `.none`
        setResolveAttempt(.verified, for: videoId)  // just minted: nothing to probe
        log.event("prefetch", "done", fields: ["videoId": videoId])
    }

    /// Record background-resolution progress on a queued item.
    func setResolveAttempt(_ attempt: ResolveAttempt, for videoId: String) {
        guard let idx = queue.firstIndex(where: { $0.videoId == videoId }) else { return }
        queue[idx].resolveAttempt = attempt
    }
}
