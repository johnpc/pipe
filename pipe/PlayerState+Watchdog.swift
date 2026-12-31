import Foundation

/// Watchdog state carried on the player: the tick timer plus what was seen last.
struct StallWatchdog {
    var timer: Timer?
    /// When progress was last observed (or the watch began).
    var silentSince: Date?
    var lastProgress: StallProgress?
    var isArmed: Bool { timer != nil }
}

/// Reloads an item whose player intends to play but has gone quiet.
///
/// After a long pause in the background the connection behind the `AVPlayer`
/// is dead, and `play()` on it produces no audio and no error: the engine sits
/// in "waiting" forever, the mini player shows a spinner, and the user hears
/// silence. The same happens when a stream URL stops answering mid-item. The
/// watchdog samples the player every few seconds while it intends to play and
/// reloads the item — through the lifecycle's `stalled` event, which shares
/// the load-failure retry budget, so it is bounded and ends in the explicit
/// Failed phase rather than looping — when nothing has arrived for long enough
/// (`StallWatchdogPolicy`). It never acts while data is arriving.
extension PlayerState {
    static let stallCheckInterval: TimeInterval = 5

    /// Keep the watchdog running exactly while the player intends to play.
    /// Called after every lifecycle event.
    func syncStallWatchdog(now: Date = Date()) {
        if phase.intendsToPlay { armStallWatchdog(now: now) } else { disarmStallWatchdog() }
    }

    func armStallWatchdog(now: Date = Date()) {
        guard !stallWatchdog.isArmed else { return }
        stallWatchdog.silentSince = now
        stallWatchdog.lastProgress = nil
        stallWatchdog.timer = Timer.scheduledTimer(withTimeInterval: Self.stallCheckInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.stallWatchdogTick() }
        }
    }

    func disarmStallWatchdog() {
        stallWatchdog.timer?.invalidate()
        stallWatchdog.timer = nil
        stallWatchdog.silentSince = nil
        stallWatchdog.lastProgress = nil
    }

    /// The timer's tick: read the live player. Nothing to judge while the item
    /// is still resolving or loading — the only player around then is the
    /// previous item's, paused — so the clock restarts until this load's
    /// player has started.
    func stallWatchdogTick(now: Date = Date()) {
        guard phase == .buffering || phase == .playing, let player else { stallWatchdog.silentSince = now; return }
        stallWatchdogTick(now: now, observed: StallObservation.read(player, position: currentTime, since: stallWatchdog.silentSince))
    }

    /// Judge one observation against the policy; reload when it says so.
    /// Injectable so the decision is unit-tested without a live AVPlayer.
    func stallWatchdogTick(now: Date, observed: StallObservation) {
        guard phase.intendsToPlay, currentIndex >= 0, currentIndex < queue.count else { disarmStallWatchdog(); return }
        if observed.engine == .playing { disarmStallWatchdog(); return }
        if let last = stallWatchdog.lastProgress, last != observed.progress {
            // Data is arriving: slow is not stalled.
            stallWatchdog.silentSince = now
        }
        stallWatchdog.lastProgress = observed.progress
        let silentFor = now.timeIntervalSince(stallWatchdog.silentSince ?? now)
        guard StallWatchdogPolicy.verdict(silentFor: silentFor, engine: observed.engine, urlDead: observed.urlDead) == .reload else { return }
        let item = queue[currentIndex]
        let isLocal = downloads?.localURLString(for: item.videoId) != nil
        log.event("stall", "watchdog reload", fields: [
            "videoId": item.videoId, "silentFor": String(Int(silentFor)), "urlDead": String(observed.urlDead),
            "engine": observed.engine.label, "at": String(Int(currentTime)),
        ])
        // The reload re-arms through the lifecycle with a fresh clock.
        disarmStallWatchdog()
        apply(.stalled(item: item, at: currentTime, isLocal: isLocal))
    }
}
