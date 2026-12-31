import AVFoundation

/// What the engine says about why nothing is audible, reduced to the three
/// cases the watchdog cares about.
enum EngineState: Equatable {
    /// Audio is coming out; the watchdog has nothing to do.
    case playing
    /// AVPlayer is waiting for data it expects to arrive
    /// (`.toMinimizeStalls`, `.evaluatingBufferingRate`). Believe it: a cold
    /// stream or a 10-hour file can take well over five seconds to first audio.
    case buffering
    /// AVPlayer is not even trying — paused on its own, or waiting for a reason
    /// that is not buffering — while we intend to play.
    case idle

    init(status: AVPlayer.TimeControlStatus, reason: AVPlayer.WaitingReason?) {
        switch status {
        case .playing: self = .playing
        case .waitingToPlayAtSpecifiedRate:
            self = (reason == .toMinimizeStalls || reason == .evaluatingBufferingRate) ? .buffering : .idle
        case .paused: self = .idle
        @unknown default: self = .idle
        }
    }

    var label: String {
        switch self {
        case .playing: return "playing"
        case .buffering: return "buffering"
        case .idle: return "idle"
        }
    }
}

/// Progress the watchdog compares between ticks: the playhead and how far the
/// item has buffered. Either moving means data is arriving — the stream is
/// alive and merely slow, which is never a reason to reload.
struct StallProgress: Equatable {
    let position: Double
    let bufferedEnd: Double
}

/// One reading of the live player.
struct StallObservation: Equatable {
    let progress: StallProgress
    let engine: EngineState
    /// The item's error log shows the server refusing its URL since the wait
    /// began (an expired or culled stream): nothing more will arrive, however
    /// long we wait.
    var urlDead: Bool = false

    /// `since`: when the current wait began, so an old, recovered error on the
    /// same item does not count.
    static func read(_ player: AVPlayer, position: Double, since: Date? = nil) -> StallObservation {
        let lastError = player.currentItem?.errorLog()?.events.last
        return StallObservation(progress: StallProgress(position: position, bufferedEnd: bufferedEnd(player.currentItem?.loadedTimeRanges ?? [])),
                                engine: EngineState(status: player.timeControlStatus, reason: player.reasonForWaitingToPlay),
                                urlDead: isDeadURL(status: lastError?.errorStatusCode, at: lastError?.date, since: since))
    }

    /// Pure: how far the item has buffered (the furthest finite range end), 0 when nothing has.
    static func bufferedEnd(_ ranges: [NSValue]) -> Double {
        ranges.map { CMTimeGetSeconds(CMTimeRangeGetEnd($0.timeRangeValue)) }.filter(\.isFinite).max() ?? 0
    }

    /// HTTP statuses that mean the URL itself is finished (see `StreamProbe.verdict`).
    static let deadStatuses: Set<Int> = [403, 404, 410]
    /// Errors logged just before the wait began still belong to it: the stall
    /// is what the error caused, and the watchdog only arms once it shows.
    static let errorLeeway: TimeInterval = 10

    /// Pure: whether the newest logged error says the URL is dead for this wait.
    static func isDeadURL(status: Int?, at: Date?, since: Date?) -> Bool {
        guard let status, deadStatuses.contains(status) else { return false }
        guard let since, let at else { return true }
        return at >= since.addingTimeInterval(-errorLeeway)
    }
}

/// Pure decision for a player that intends to play but has gone quiet: a
/// stream whose connection died while the app was suspended, or a URL that
/// stopped answering. AVFoundation reports neither as an error — the player
/// just waits — so `PlayerState+Watchdog` watches for progress and asks here.
enum StallWatchdogPolicy {
    /// While the engine says it is buffering, how long with *nothing* arriving
    /// before we stop believing it. Generous on purpose (see `EngineState`).
    static let budget: TimeInterval = 20
    /// When the engine is not buffering at all, how long to wait before acting.
    static let idleGrace: TimeInterval = 5

    enum Verdict: Equatable {
        case wait
        /// Re-resolve the item and rebuild its player at the same position.
        case reload
    }

    /// - Parameters:
    ///   - silentFor: seconds since the last observed progress (or since the
    ///     wait began). The caller resets it whenever progress is seen, so a
    ///     slow-but-alive stream never reaches the budget.
    ///   - engine: what the player says it is doing right now.
    ///   - urlDead: the server has refused the URL (`StallObservation.urlDead`);
    ///     waiting out the budget would only spend the background time the
    ///     reload needs.
    static func verdict(silentFor: TimeInterval, engine: EngineState, urlDead: Bool = false) -> Verdict {
        switch engine {
        case .playing: return .wait
        case .buffering: return urlDead || silentFor >= budget ? .reload : .wait
        case .idle: return urlDead || silentFor >= idleGrace ? .reload : .wait
        }
    }
}
