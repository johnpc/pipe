import Foundation

/// Periodic playback-time handling for PlayerState, extracted from the time
/// observer closure so it is directly unit-testable.
extension PlayerState {
    /// Handle a periodic playback-time update: publish the current time, adopt a
    /// valid item duration, and persist progress.
    func handleProgress(currentTime time: Double, itemDuration: Double?) {
        // A fresh item reports an invalid time (NaN seconds) until it is
        // ready; writing that would render as 0:00 and, below, wrongly count
        // as the pending seek having landed.
        guard time.isFinite, time >= 0 else { return }
        // Until a pending seek lands the player still reports its old
        // position (0:00 on a fresh item); showing it would make the clock
        // drop below where playback is about to continue.
        if let target = seekingTo {
            if time < target - 1 { return }
            seekingTo = nil
        }
        self.currentTime = time
        if let d = itemDuration, d.isFinite, d > 0 { self.duration = d }
        if let vid = currentVideoId {
            if RecentsPolicy.recordsProgress(for: vid, in: queue) { recents?.updateTimestamp(videoId: vid, timestamp: time) }
            updateCurrentChapter(for: vid, at: time)
        }
        logProgressHeartbeat(at: time)
        prefetchNextIfNeeded(at: time)
    }
}
