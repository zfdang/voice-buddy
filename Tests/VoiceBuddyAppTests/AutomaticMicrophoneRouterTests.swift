import XCTest
@testable import VoiceBuddyApp

final class AutomaticMicrophoneRouterTests: XCTestCase {
    private let window = AutomaticMicrophoneRouter.sampleRate / 10

    func testStartsWithActiveMicrophoneAndSwitchesWithoutRepeatingAudio() {
        var router = AutomaticMicrophoneRouter(preferredUID: "built-in")
        var segments: [AutomaticMicrophoneRouter.Segment] = []

        for index in 0 ..< 4 {
            let externalActive = index < 2
            let start = index * window
            // Deliver the devices in the opposite order from the system preference.
            segments += send(externalActive ? 0.1 : 0, from: "external", at: start, to: &router)
            segments += send(externalActive ? 0 : 0.1, from: "built-in", at: start, to: &router)
        }
        segments += router.finish()

        XCTAssertEqual(segments.map(\.uid), ["external", "external", "built-in", "built-in"])
        XCTAssertEqual(segments.map(\.changedSource), [true, false, true, false])
        XCTAssertEqual(segments.flatMap(\.samples).count, 4 * window)
        XCTAssertTrue(segments.flatMap(\.samples).allSatisfy { abs($0) == 0.1 })
    }

    func testSticksToPreferredMicrophoneUntilLouderSignalPersists() {
        var router = AutomaticMicrophoneRouter(preferredUID: "built-in")
        var segments: [AutomaticMicrophoneRouter.Segment] = []

        for (index, external) in [Float(0.01), 0.15, 0.05, 0.15, 0.15].enumerated() {
            segments += send(0.05, from: "built-in", at: index * window, to: &router)
            segments += send(external, from: "external", at: index * window, to: &router)
        }
        segments += router.finish()

        XCTAssertEqual(segments.map(\.uid), ["built-in", "built-in", "built-in", "built-in", "external"])
    }

    func testMissingPreferredDeviceDoesNotStallAndStopDrainsPartialWindow() {
        var router = AutomaticMicrophoneRouter(preferredUID: "built-in")
        let audio = [Float](repeating: 0.02, count: 7)
        let initial = audio.withUnsafeBufferPointer { router.append($0, from: "external", at: 30) }
        let tail = router.finish()

        XCTAssertTrue(initial.isEmpty)
        XCTAssertEqual(tail.map(\.uid), ["external"])
        XCTAssertEqual(tail.flatMap(\.samples), audio)
    }

    func testQuietDevicesKeepTheSystemDefault() {
        var router = AutomaticMicrophoneRouter(preferredUID: "built-in")
        _ = send(0, from: "built-in", at: 0, to: &router)
        _ = send(0.001, from: "external", at: 0, to: &router)

        XCTAssertEqual(router.finish().map(\.uid), ["built-in"])
    }

    private func send(
        _ volume: Float, from uid: String, at frame: Int, to router: inout AutomaticMicrophoneRouter
    ) -> [AutomaticMicrophoneRouter.Segment] {
        let audio = (0 ..< window).map { $0.isMultiple(of: 2) ? volume : -volume }
        return audio.withUnsafeBufferPointer { router.append($0, from: uid, at: frame) }
    }
}
