import AVFoundation

/// Pure decisions for audio-session events, so the behavior is unit-testable
/// without a real AVAudioSession.
enum AudioSessionPolicy {
    /// On an interruption ending, whether to resume: only when the system says
    /// it's appropriate (the `.shouldResume` option) and we were playing before.
    static func shouldResumeAfterInterruption(optionsRawValue: UInt, wasPlaying: Bool) -> Bool {
        let options = AVAudioSession.InterruptionOptions(rawValue: optionsRawValue)
        return wasPlaying && options.contains(.shouldResume)
    }

    /// On a route change, whether to pause: when the old output became
    /// unavailable (e.g. headphones unplugged) — the iOS HIG expectation.
    static func shouldPauseOnRouteChange(reasonRawValue: UInt) -> Bool {
        AVAudioSession.RouteChangeReason(rawValue: reasonRawValue) == .oldDeviceUnavailable
    }

    /// Name of an interruption's reason (`AVAudioSessionInterruptionReasonKey`)
    /// for the log. `routeDisconnected` matters most: a Bluetooth drop raises
    /// an interruption that never gets its `.ended`, so a resume that waits for
    /// one never comes. `appWasSuspended` (raw 1) is what the deprecated
    /// `wasSuspended` option used to say; it is read by raw value since Apple
    /// retired the constant.
    static func interruptionReasonName(_ raw: UInt?) -> String {
        guard let raw else { return "none" }
        switch AVAudioSession.InterruptionReason(rawValue: raw) {
        case .default?: return "default"
        case .builtInMicMuted?: return "builtInMicMuted"
        case .routeDisconnected?: return "routeDisconnected"
        default: return raw == 1 ? "appWasSuspended" : "other(\(raw))"
        }
    }

    /// Name of a route change's reason for the log.
    static func routeChangeReasonName(_ raw: UInt) -> String {
        switch AVAudioSession.RouteChangeReason(rawValue: raw) {
        case .newDeviceAvailable?: return "newDeviceAvailable"
        case .oldDeviceUnavailable?: return "oldDeviceUnavailable"
        case .categoryChange?: return "categoryChange"
        case .override?: return "override"
        case .wakeFromSleep?: return "wakeFromSleep"
        case .noSuitableRouteForCategory?: return "noSuitableRouteForCategory"
        case .routeConfigurationChange?: return "routeConfigurationChange"
        case .unknown?: return "unknown"
        default: return "other(\(raw))"
        }
    }
}
