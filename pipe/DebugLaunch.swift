import Foundation

/// Hooks for driving a Debug build from the host with no finger on the screen
/// (a device-signed build installed and launched with `devicectl`). Read from
/// the environment, which `devicectl device process launch` can set; compiled
/// out of Release, so a shipped build ignores them entirely. The `--uitest`
/// launch arguments are the other family of hooks, but those wipe persisted
/// state, which a device check of the real queue must not do.
enum DebugLaunch {
    static let autoplayKey = "PIPE_AUTOPLAY"
    static let resumeThresholdKey = "PIPE_RESUME_THRESHOLD"

    /// What `PIPE_AUTOPLAY` asks for at boot.
    enum Autoplay: Equatable {
        /// `1`: resume the restored queue.
        case restoredQueue
        /// Any other value: play that video id from the configured instance.
        case video(String)
    }

    #if DEBUG
    /// `PIPE_AUTOPLAY=1` or `PIPE_AUTOPLAY=<videoId>`: start playing as soon
    /// as the app is up. MediaRemote routes lock-screen and headphone commands
    /// to the client that most recently started audio, so a build must have
    /// played once before a scripted `play` can reach it — and a device whose
    /// queue is empty needs something to play.
    static func autoplay(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Autoplay? {
        guard let raw = env[autoplayKey]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        return raw == "1" ? .restoredQueue : .video(raw)
    }

    /// `PIPE_RESUME_THRESHOLD=<seconds>`: how long a pause must last before
    /// Play rebuilds from a fresh URL (`StreamFreshness.resumeRefreshAfter`).
    static func resumeThreshold(_ env: [String: String] = ProcessInfo.processInfo.environment) -> TimeInterval? {
        env[resumeThresholdKey].flatMap(TimeInterval.init)
    }
    #else
    static func autoplay(_ env: [String: String] = [:]) -> Autoplay? { nil }
    static func resumeThreshold(_ env: [String: String] = [:]) -> TimeInterval? { nil }
    #endif
}
