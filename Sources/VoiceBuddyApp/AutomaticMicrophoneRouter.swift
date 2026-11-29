import Accelerate

/// Compares time-aligned mono audio from the same capture session.
struct AutomaticMicrophoneRouter {
    static let sampleRate = 16_000
    private static let windowFrames = sampleRate / 10
    private static let minimumWaitFrames = 4 * windowFrames
    private static let maximumWaitFrames = 10 * windowFrames
    private static let activityThreshold: Float = 0.002
    private static let switchRatio: Float = 2 // 6 dB

    struct Segment {
        let uid: String
        let samples: ArraySlice<Float>
        let changedSource: Bool
    }

    private struct Track {
        var samples = [Float](repeating: 0, count: windowFrames)
        var firstFrame = windowFrames
        var endFrame = 0
        var capturedFrames = 0

        mutating func write(_ data: UnsafeBufferPointer<Float>.SubSequence, at offset: Int) {
            samples.replaceSubrange(offset ..< offset + data.count, with: data)
            firstFrame = min(firstFrame, offset)
            endFrame = max(endFrame, offset + data.count)
            capturedFrames += data.count
        }

        var signalLevel: Float {
            let audio = samples[firstFrame ..< endFrame]
            var mean: Float = 0
            var meanSquare: Float = 0
            audio.withUnsafeBufferPointer { buffer in
                vDSP_meanv(buffer.baseAddress!, 1, &mean, vDSP_Length(buffer.count))
                vDSP_measqv(buffer.baseAddress!, 1, &meanSquare, vDSP_Length(buffer.count))
            }
            return sqrt(max(0, meanSquare - mean * mean))
        }
    }

    private var pending: [Int: [String: Track]] = [:]
    private var nextFrameBySource: [String: Int]
    private var finalizedThrough = 0
    private var newestFrame = 0
    private var waitFrames = minimumWaitFrames
    private var activeUID: String
    private var challengerUID: String?

    init(preferredUID: String, sourceUIDs: Set<String>) {
        activeUID = preferredUID
        nextFrameBySource = Dictionary(uniqueKeysWithValues: sourceUIDs.map { ($0, 0) })
    }

    mutating func append(_ samples: UnsafeBufferPointer<Float>, from uid: String, at frame: Int) -> [Segment] {
        guard !samples.isEmpty, frame >= 0, let lastEnd = nextFrameBySource[uid] else { return [] }
        let previousEnd = lastEnd == 0 ? frame : lastEnd
        // Allow small differences between the resampler output size and the next timestamp.
        let start = abs(previousEnd - frame) <= 16 ? previousEnd : frame
        let end = start + samples.count
        var cursor = max(start, previousEnd, finalizedThrough)
        guard cursor < end else { return [] }
        nextFrameBySource[uid] = end

        while cursor < end {
            let offset = cursor % Self.windowFrames
            let count = min(Self.windowFrames - offset, end - cursor)
            let sampleIndex = cursor - start
            pending[cursor - offset, default: [:]][uid, default: Track()]
                .write(samples[sampleIndex ..< sampleIndex + count], at: offset)
            cursor += count
        }
        newestFrame = max(newestFrame, end)
        waitFrames = min(Self.maximumWaitFrames, max(waitFrames, samples.count + 2 * Self.windowFrames))
        // Wait until every input reaches the window boundary. Cap the wait so a
        // disconnected input or an input that never produced samples can't block dictation.
        let allSourcesThrough = nextFrameBySource.values.min() ?? 0
        return drain(through: max(allSourcesThrough, newestFrame - waitFrames))
    }

    mutating func finish() -> [Segment] {
        drain(through: newestFrame + Self.windowFrames)
    }

    private mutating func drain(through frame: Int) -> [Segment] {
        let boundary = frame - frame % Self.windowFrames
        let ready = pending.keys.filter { $0 < boundary }.sorted()
        finalizedThrough = max(finalizedThrough, boundary)
        return ready.compactMap { start in
            guard let tracks = pending.removeValue(forKey: start) else { return nil }
            return select(from: tracks)
        }
    }

    private mutating func select(from tracks: [String: Track]) -> Segment? {
        guard let mostFrames = tracks.values.map(\.capturedFrames).max() else { return nil }
        let levels = tracks.compactMapValues { track in
            track.capturedFrames * 2 >= mostFrames ? track.signalLevel : nil
        }
        guard let strongest = levels.keys.sorted().max(by: { levels[$0, default: 0] < levels[$1, default: 0] }) else { return nil }
        let currentLevel = levels[activeUID]
        let strongestLevel = levels[strongest, default: 0]
        let previousUID = activeUID

        if currentLevel == nil {
            activeUID = strongest
            challengerUID = nil
        } else if strongest != activeUID, let currentLevel,
                  strongestLevel >= max(Self.activityThreshold, currentLevel * Self.switchRatio) {
            if currentLevel < Self.activityThreshold || challengerUID == strongest {
                activeUID = strongest
                challengerUID = nil
            } else {
                challengerUID = strongest
            }
        } else {
            challengerUID = nil
        }

        guard let track = tracks[activeUID] else { return nil }
        return Segment(uid: activeUID, samples: track.samples[track.firstFrame ..< track.endFrame],
                       changedSource: activeUID != previousUID)
    }
}
