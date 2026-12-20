import Foundation

/// Pure decision for whether a queue item's stored stream URLs are stale and
/// should be re-resolved before playback. Piped/googlevideo URLs are
/// time-limited, so an item paused overnight — or a long video whose URL
/// expires mid-play — needs a fresh URL fetched from its videoId.
enum StreamFreshness {
    /// URLs older than this are treated as expired and re-resolved. Conservative
    /// vs. typical googlevideo lifetimes (~6h), leaving ample margin.
    static let maxAge: TimeInterval = 3600  // 1 hour

    /// Whether `item` needs re-resolution as of `now`.
    /// - Local/downloaded playback never needs it (caller passes `isLocal`).
    /// - A missing `resolvedAt` (queue persisted before the field existed, or an
    ///   item with no known resolve time) counts as stale.
    static func needsRefresh(resolvedAt: Date?, now: Date, isLocal: Bool) -> Bool {
        if isLocal { return false }
        guard let resolvedAt else { return true }
        return now.timeIntervalSince(resolvedAt) >= maxAge
    }
}

/// How `playItem` treats an item's stored URLs.
enum RefreshMode: Equatable {
    /// Re-resolve only when the URLs are stale (`StreamFreshness.needsRefresh`).
    case ifStale
    /// Re-resolve unconditionally: the stored URL is known to be dead.
    case force
    /// Play the stored URLs as they are (they were just resolved).
    case never
}

extension StreamFreshness {
    /// Whether to fetch a fresh URL before playing, for the given mode.
    static func shouldRefresh(_ mode: RefreshMode, resolvedAt: Date?, now: Date, isLocal: Bool) -> Bool {
        switch mode {
        case .never: return false
        case .force: return !isLocal
        case .ifStale: return needsRefresh(resolvedAt: resolvedAt, now: now, isLocal: isLocal)
        }
    }
}

extension StreamFreshness {
    /// A pause at least this long makes Play rebuild the item from a fresh URL
    /// instead of trusting the paused player. iOS suspends the app soon after
    /// its audio stops; the connection behind the old `AVPlayer` dies with it,
    /// and `play()` on that player can sit silent with no error to recover
    /// from. Minutes, not hours: a re-resolve is one request, and the position
    /// is kept, so refreshing a little too eagerly costs nothing audible.
    static let resumeRefreshAfter: TimeInterval = 600  // 10 minutes

    /// Whether Play on a paused item should re-resolve first: the stored URL
    /// has aged past `maxAge`, or the pause itself lasted `threshold` or more.
    /// Local files never need it. A pause of unknown length (`pausedAt` nil —
    /// e.g. a queue restored at launch, which has no player to resume anyway)
    /// does not count on its own.
    static func shouldRefreshOnResume(resolvedAt: Date?, pausedAt: Date?, now: Date, isLocal: Bool,
                                      threshold: TimeInterval = resumeRefreshAfter) -> Bool {
        if isLocal { return false }
        if needsRefresh(resolvedAt: resolvedAt, now: now, isLocal: false) { return true }
        guard let pausedAt else { return false }
        return now.timeIntervalSince(pausedAt) >= threshold
    }
}
