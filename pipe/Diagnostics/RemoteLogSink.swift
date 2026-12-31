import Foundation

/// Opt-in sink that uploads structured records to the pipe-logs backend
/// (API Gateway → Lambda → S3). Batches entries and flushes on a threshold so
/// we don't POST per event. Off unless the user enables diagnostics upload.
///
/// A batch is kept until the server has accepted it. The upload the app was
/// making as iOS suspended it (the seconds after a stream died in the
/// background — exactly the records that explain a queue that stopped) used
/// to vanish with the request; now it is retried by the next flush.
final class RemoteLogSink: PlaybackLogSink {
    private let endpoint: URL
    private let apiKey: String
    private let identity: DeviceIdentity
    private let session: URLSession
    private let batchSize: Int
    private let queue = DispatchQueue(label: "com.johncorser.pipe.remotelog")
    private var pending: [PlaybackLogEntry] = []
    /// Bound on what an offline stretch can accumulate; the oldest go first.
    static let maxPending = 400

    init(endpoint: URL, apiKey: String, identity: DeviceIdentity,
         session: URLSession = .shared, batchSize: Int = 5) {
        self.endpoint = endpoint
        self.apiKey = apiKey
        self.identity = identity
        self.session = session
        self.batchSize = max(1, batchSize)
        observeAppLifecycle()
    }

    func write(_ entry: PlaybackLogEntry) {
        queue.async {
            self.pending.append(entry)
            if self.pending.count >= self.batchSize { self.flushLocked() }
        }
    }

    /// Upload whatever is buffered (e.g. when the app backgrounds). Passive
    /// listening emits few events, so time/lifecycle flushes — not just the
    /// batch threshold — are what actually get logs off the device.
    func flush() { queue.async { self.flushLocked() } }

    /// Entries not yet accepted by the server (for tests).
    var pendingCount: Int { queue.sync { pending.count } }

    private func flushLocked() {
        guard !pending.isEmpty else { return }
        let batch = pending
        pending.removeAll()
        guard let body = try? JSONSerialization.data(withJSONObject: RemoteLogSink.payload(batch, identity: identity)) else { return }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.httpBody = body
        session.dataTask(with: req) { [weak self] _, response, error in
            guard let self, !Self.accepted(response: response, error: error) else { return }
            self.queue.async { self.requeue(batch) }
        }.resume()
    }

    /// Put a rejected batch back in front of anything written since, so order
    /// survives, trimming the oldest past `maxPending`.
    private func requeue(_ batch: [PlaybackLogEntry]) {
        pending = Array((batch + pending).suffix(Self.maxPending))
    }

    /// Pure: did the server take the batch?
    static func accepted(response: URLResponse?, error: Error?) -> Bool {
        guard error == nil, let http = response as? HTTPURLResponse else { return false }
        return (200...299).contains(http.statusCode)
    }

    /// Build the request payload — a pure function so it's unit-testable.
    static func payload(_ entries: [PlaybackLogEntry], identity: DeviceIdentity) -> [String: Any] {
        [
            "deviceId": identity.deviceId,
            "sessionId": identity.sessionId,
            "appVersion": identity.appVersion,
            "records": entries.map { entry -> [String: Any] in
                [
                    "ts": Int(entry.time.timeIntervalSince1970 * 1000),
                    "category": entry.category,
                    "message": entry.message,
                    "fields": entry.fields,
                ]
            },
        ]
    }
}
