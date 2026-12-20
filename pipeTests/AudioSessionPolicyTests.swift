import Testing
import AVFoundation
@testable import pipe

struct AudioSessionPolicyTests {
    @Test func resumesOnlyWhenShouldResumeAndWasPlaying() {
        let resume = AVAudioSession.InterruptionOptions.shouldResume.rawValue
        #expect(AudioSessionPolicy.shouldResumeAfterInterruption(optionsRawValue: resume, wasPlaying: true) == true)
        #expect(AudioSessionPolicy.shouldResumeAfterInterruption(optionsRawValue: resume, wasPlaying: false) == false)
    }

    @Test func doesNotResumeWithoutShouldResumeOption() {
        #expect(AudioSessionPolicy.shouldResumeAfterInterruption(optionsRawValue: 0, wasPlaying: true) == false)
    }

    @Test func pausesOnlyWhenOldDeviceUnavailable() {
        let unplugged = AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        let newDevice = AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue
        #expect(AudioSessionPolicy.shouldPauseOnRouteChange(reasonRawValue: unplugged) == true)
        #expect(AudioSessionPolicy.shouldPauseOnRouteChange(reasonRawValue: newDevice) == false)
    }

    @Test func interruptionReasonsAreNamed() {
        #expect(AudioSessionPolicy.interruptionReasonName(nil) == "none")
        #expect(AudioSessionPolicy.interruptionReasonName(AVAudioSession.InterruptionReason.default.rawValue) == "default")
        #expect(AudioSessionPolicy.interruptionReasonName(AVAudioSession.InterruptionReason.builtInMicMuted.rawValue) == "builtInMicMuted")
        #expect(AudioSessionPolicy.interruptionReasonName(AVAudioSession.InterruptionReason.routeDisconnected.rawValue) == "routeDisconnected")
        #expect(AudioSessionPolicy.interruptionReasonName(1) == "appWasSuspended")
        #expect(AudioSessionPolicy.interruptionReasonName(99) == "other(99)")
    }

    @Test func routeChangeReasonsAreNamed() {
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue) == "oldDeviceUnavailable")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue) == "newDeviceAvailable")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.categoryChange.rawValue) == "categoryChange")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.override.rawValue) == "override")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.wakeFromSleep.rawValue) == "wakeFromSleep")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue) == "noSuitableRouteForCategory")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.routeConfigurationChange.rawValue) == "routeConfigurationChange")
        #expect(AudioSessionPolicy.routeChangeReasonName(AVAudioSession.RouteChangeReason.unknown.rawValue) == "unknown")
        #expect(AudioSessionPolicy.routeChangeReasonName(99) == "other(99)")
    }
}
