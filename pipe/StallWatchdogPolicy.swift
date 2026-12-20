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

    static func read(_ player: AVPlayer, position: Double) -> StallObservation {
        let ends = (player.currentItem?.loadedTimeRanges ?? []).compactMap { value -> Double? in
            let range = value.timeRangeValue
            let end = CMTimeGetSeconds(CMTimeAdd(range.start, range.duration))
            return end.isFinite ? end : nil
        }
        return StallObservation(progress: StallProgress(position: position, bufferedEnd: ends.max() ?? 0),
                                engine: EngineState(status: player.timeControlStatus, reason: player.reasonForWaitingToPlay))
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
    static func verdict(silentFor: TimeInterval, engine: EngineState) -> Verdict {
        switch engine {
        case .playing: return .wait
        case .buffering: return silentFor >= budget ? .reload : .wait
        case .idle: return silentFor >= idleGrace ? .reload : .wait
        }
    }
}
