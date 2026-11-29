import CoreAudio
import XCTest
@testable import VoiceBuddyApp

final class RecorderTests: XCTestCase {
    func testAutomaticCaptureOnlyAllowsKnownHardwareTransports() {
        XCTAssertTrue(AudioDevices.supportsAutomaticCapture(transportType: kAudioDeviceTransportTypeBuiltIn))
        XCTAssertTrue(AudioDevices.supportsAutomaticCapture(transportType: kAudioDeviceTransportTypeUSB))
        XCTAssertTrue(AudioDevices.supportsAutomaticCapture(transportType: kAudioDeviceTransportTypeBluetooth))
        XCTAssertFalse(AudioDevices.supportsAutomaticCapture(transportType: kAudioDeviceTransportTypeVirtual))
        XCTAssertFalse(AudioDevices.supportsAutomaticCapture(transportType: kAudioDeviceTransportTypeAggregate))
        XCTAssertFalse(AudioDevices.supportsAutomaticCapture(transportType: kAudioDeviceTransportTypeUnknown))
    }

    func testUnavailableDeviceFallsBackToDefaultWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["VOICE_BUDDY_TEST_MICROPHONE"] != nil else {
            throw XCTSkip("Set VOICE_BUDDY_TEST_MICROPHONE to test microphone fallback")
        }
        let recorder = Recorder()
        let name = try recorder.start(deviceUID: "voice-buddy-nonexistent-test-device")
        defer { _ = recorder.stop() }
        XCTAssertFalse(name.isEmpty)
    }

    func testSelectedMicrophoneCaptureWhenRequested() throws {
        guard let name = ProcessInfo.processInfo.environment["VOICE_BUDDY_TEST_MICROPHONE"] else {
            throw XCTSkip("Set VOICE_BUDDY_TEST_MICROPHONE to test a connected input device")
        }
        let uid = try XCTUnwrap(AudioDevices.devices().first { $0.1 == name }?.0)
        let recorder = Recorder()
        let actualName = try recorder.start(deviceUID: uid)
        XCTAssertEqual(actualName, name)
        let duration = Double(ProcessInfo.processInfo.environment["VOICE_BUDDY_TEST_DURATION"] ?? "5") ?? 5
        Thread.sleep(forTimeInterval: duration)
        let result = recorder.stop()
        XCTAssertGreaterThan(result.diagnostics.callbacks, 0)
        XCTAssertGreaterThan(Double(result.samples.count), duration * 16000 * 0.8, "Capture must remain active for most of the recording")
        XCTAssertEqual(result.diagnostics.conversionFailures, 0)
    }

    func testAutomaticCaptureCombinesConcurrentInputsIntoOneTimelineWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["VOICE_BUDDY_TEST_MULTIPLE_MICROPHONES"] != nil else {
            throw XCTSkip("Set VOICE_BUDDY_TEST_MULTIPLE_MICROPHONES to test two or more working inputs")
        }
        let recorder = Recorder()
        try recorder.start(deviceUID: Recorder.automaticDeviceUID)
        let duration = 2.0
        Thread.sleep(forTimeInterval: duration)
        let liveSamples = recorder.currentSamples.count
        let result = recorder.stop()

        let expectedSamples = duration * Double(AutomaticMicrophoneRouter.sampleRate)
        XCTAssertGreaterThan(Double(liveSamples), expectedSamples * 0.7)
        XCTAssertGreaterThan(Double(result.samples.count), expectedSamples * 0.8)
        XCTAssertLessThan(Double(result.samples.count), expectedSamples * 1.2)
        XCTAssertGreaterThan(Double(result.diagnostics.outputFrames), expectedSamples * 1.5)
        XCTAssertEqual(result.diagnostics.conversionFailures, 0)
    }
}
