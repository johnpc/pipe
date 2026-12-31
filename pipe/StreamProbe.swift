import Foundation

/// Asks whether a stored stream URL still answers, before the player is
/// handed it. A URL can be dead while its `resolvedAt` says it is young: the
/// instance serves a cached answer that is itself up to an hour old, YouTube
/// culls URLs early, and googlevideo URLs are bound to the network they were
/// minted on. Only a request tells — and asking two minutes before the hand-off,
/// while audio still plays, costs nothing; finding out at the hand-off in the
/// background costs the whole queue.
protocol StreamProbing {
    /// `true` when the URL answers, `false` when the server refuses it, `nil`
    /// when the probe could not tell (offline, timeout, a server error).
    func isAlive(_ url: URL) async -> Bool?
}

struct StreamProbe: StreamProbing {
    var session: URLSession = .shared
    /// Short on purpose: a probe that drags is "unknown", never a stall.
    static let timeout: TimeInterval = 8

    func isAlive(_ url: URL) async -> Bool? {
        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        // A sliver is enough: an HLS playlist is small anyway, and a direct
        // media URL would otherwise stream the whole file.
        request.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return Self.verdict(status: (response as? HTTPURLResponse)?.statusCode)
    }

    /// Pure: what an HTTP status says about the URL. Only a client-side refusal
    /// (403 expired/denied, 404/410 gone) is a dead URL; a 429 or a 5xx is the
    /// server's moment, not the URL's, so it stays unknown and the stored URL
    /// is kept rather than re-resolved into the same trouble.
    static func verdict(status: Int?) -> Bool? {
        guard let status else { return nil }
        if (200...299).contains(status) { return true }
        if (400...499).contains(status) && status != 429 { return false }
        return nil
    }
}
