import XCTest
@testable import VoiceBuddyApp

final class AutomaticMicrophoneRouterTests: XCTestCase {
    private let window = AutomaticMicrophoneRouter.sampleRate / 10

    private func makeRouter() -> AutomaticMicrophoneRouter {
        AutomaticMicrophoneRouter(preferredUID: "built-in", sourceUIDs: ["built-in", "external"])
    }

    func testStartsWithActiveMicrophoneAndSwitchesWithoutRepeatingAudio() {
        var router = makeRouter()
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
        var router = makeRouter()
        var segments: [AutomaticMicrophoneRouter.Segment] = []

        for (index, external) in [Float(0.01), 0.15, 0.05, 0.15, 0.15].enumerated() {
            segments += send(0.05, from: "built-in", at: index * window, to: &router)
            segments += send(external, from: "external", at: index * window, to: &router)
        }
        segments += router.finish()

        XCTAssertEqual(segments.map(\.uid), ["built-in", "built-in", "built-in", "built-in", "external"])
    }

    func testMissingPreferredDeviceDoesNotStallAndStopDrainsPartialWindow() {
        var router = makeRouter()
        let audio = [Float](repeating: 0.02, count: 7)
        let initial = audio.withUnsafeBufferPointer { router.append($0, from: "external", at: 30) }
        let tail = router.finish()

        XCTAssertTrue(initial.isEmpty)
        XCTAssertEqual(tail.map(\.uid), ["external"])
        XCTAssertEqual(tail.flatMap(\.samples), audio)
    }

    func testQuietDevicesKeepTheSystemDefault() {
        var router = makeRouter()
        _ = send(0, from: "built-in", at: 0, to: &router)
        let segments = send(0.001, from: "external", at: 0, to: &router) + router.finish()

        XCTAssertEqual(segments.map(\.uid), ["built-in"])
    }

    func testDelayed200MillisecondPacketsAreRoutedAlongside20MillisecondPackets() {
        var router = makeRouter()
        let shortPacket = window / 5
        let firstDelivery = 2 * window + 2 * shortPacket
        let slowLoud = signal(0.09, period: 80, count: 2 * window)
        let slowQuiet = signal(0, period: 80, count: 2 * window)
        let fastQuiet = signal(0.01, period: 32, count: 2 * window)
        let fastLoud = signal(0.13, period: 32, count: 2 * window)
        let fastAudio = fastQuiet + fastLoud
        var segments: [AutomaticMicrophoneRouter.Segment] = []

        for start in stride(from: 0, to: firstDelivery, by: shortPacket) {
            let packet = fastAudio[start ..< start + shortPacket]
            segments += packet.withUnsafeBufferPointer { router.append($0, from: "external", at: start) }
        }
        XCTAssertTrue(segments.isEmpty)
        segments += slowLoud.withUnsafeBufferPointer { router.append($0, from: "built-in", at: 0) }
        XCTAssertEqual(segments.map(\.uid), ["built-in", "built-in"])

        for start in stride(from: firstDelivery, to: fastAudio.count, by: shortPacket) {
            let packet = fastAudio[start ..< start + shortPacket]
            segments += packet.withUnsafeBufferPointer { router.append($0, from: "external", at: start) }
        }
        segments += slowQuiet.withUnsafeBufferPointer { router.append($0, from: "built-in", at: 2 * window) }
        segments += router.finish()

        XCTAssertEqual(segments.map(\.uid), ["built-in", "built-in", "external", "external"])
        XCTAssertEqual(segments.map(\.changedSource), [false, false, true, false])
        XCTAssertEqual(segments.flatMap(\.samples), slowLoud + fastLoud)
    }

    func testStalledInputCannotBlockOutputAndCanRejoinAtNextWindow() {
        var router = makeRouter()
        var segments: [AutomaticMicrophoneRouter.Segment] = []
        for index in 0 ..< 5 {
            segments += send(0, from: "external", at: index * window, to: &router)
        }
        XCTAssertEqual(segments.map(\.uid), ["external"])

        let resumed = signal(0.09, period: 80, count: 2 * window)
        segments += resumed.withUnsafeBufferPointer { router.append($0, from: "built-in", at: 0) }
        segments += router.finish()

        XCTAssertEqual(segments.map(\.uid), ["external", "built-in", "external", "external", "external"])
        let leadingSilence = [Float](repeating: 0, count: window)
        let trailingSilence = [Float](repeating: 0, count: 3 * window)
        XCTAssertEqual(segments.flatMap(\.samples), leadingSilence + resumed.suffix(window) + trailingSilence)
    }

    func testLargePacketsExtendTheWaitForOtherInputs() {
        var router = makeRouter()
        let quiet = signal(0, period: 80, count: 6 * window)
        let early = quiet.withUnsafeBufferPointer { router.append($0, from: "built-in", at: 0) }
        XCTAssertTrue(early.isEmpty)

        let sent = send(0.08, from: "external", at: 0, to: &router)
        XCTAssertEqual(sent.map(\.uid), ["external"])
    }

    func testSelectedPartialWindowDoesNotPadToAnotherInputsCoverage() {
        var router = makeRouter()
        let selectedAudio = signal(0.09, period: 80, count: window - 160)
        _ = selectedAudio.withUnsafeBufferPointer { router.append($0, from: "built-in", at: 160) }
        let segments = send(0, from: "external", at: 0, to: &router)

        XCTAssertEqual(segments.map(\.uid), ["built-in"])
        XCTAssertEqual(segments.flatMap(\.samples), selectedAudio)
    }

    private func signal(_ volume: Float, period: Int, count: Int) -> [Float] {
        (0 ..< count).map { $0 % period < period / 2 ? volume : -volume }
    }

    private func send(
        _ volume: Float, from uid: String, at frame: Int, to router: inout AutomaticMicrophoneRouter
    ) -> [AutomaticMicrophoneRouter.Segment] {
        let audio = (0 ..< window).map { $0.isMultiple(of: 2) ? volume : -volume }
        return audio.withUnsafeBufferPointer { router.append($0, from: uid, at: frame) }
    }
}
