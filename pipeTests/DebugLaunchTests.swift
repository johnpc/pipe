import Testing
import Foundation
@testable import pipe

/// The host-driven Debug hooks (tests build Debug, so the live branch is under test).
struct DebugLaunchTests {
    @Test func autoplayResumesTheQueueOrPlaysAVideo() {
        #expect(DebugLaunch.autoplay(["PIPE_AUTOPLAY": "1"]) == .restoredQueue)
        #expect(DebugLaunch.autoplay(["PIPE_AUTOPLAY": "YSI6GnYLK84"]) == .video("YSI6GnYLK84"))
        #expect(DebugLaunch.autoplay(["PIPE_AUTOPLAY": " "]) == nil)
        #expect(DebugLaunch.autoplay([:]) == nil)
    }

    @Test func resumeThresholdParsesSeconds() {
        #expect(DebugLaunch.resumeThreshold(["PIPE_RESUME_THRESHOLD": "120"]) == 120)
        #expect(DebugLaunch.resumeThreshold(["PIPE_RESUME_THRESHOLD": "soon"]) == nil)
        #expect(DebugLaunch.resumeThreshold([:]) == nil)
    }

    @Test func keysAreTheDocumentedNames() {
        #expect(DebugLaunch.autoplayKey == "PIPE_AUTOPLAY")
        #expect(DebugLaunch.resumeThresholdKey == "PIPE_RESUME_THRESHOLD")
    }
}
