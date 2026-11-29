import AVFoundation
import Accelerate
import CoreAudio

struct CaptureDiagnostics {
    var callbacks = 0
    var inputFrames = 0
    var outputFrames = 0
    var allocationFailures = 0
    var conversionFailures = 0
    var emptyOutputBuffers = 0
    var lastConversionErrorCode: Int?

    mutating func record(inputFrames: Int, outputFrames: Int, allocated: Bool, conversionFailed: Bool, errorCode: Int?) {
        callbacks += 1
        self.inputFrames += inputFrames
        self.outputFrames += outputFrames
        if !allocated { allocationFailures += 1 }
        if conversionFailed { conversionFailures += 1; lastConversionErrorCode = errorCode }
        if allocated && !conversionFailed && outputFrames == 0 { emptyOutputBuffers += 1 }
    }
}

final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    static let automaticDeviceUID = "voice-buddy:automatic-microphone"

    private final class CaptureSource {
        let device: AVCaptureDevice
        var converter: AVAudioConverter?
        var format: AVAudioFormat?

        init(device: AVCaptureDevice) {
            self.device = device
        }
    }

    private var session: AVCaptureSession?
    private let captureQueue = DispatchQueue(label: "VoiceBuddy.audioCapture")
    private let lock = NSLock()
    private var samples: [Float] = []
    private var level: Float = 0
    private var diagnostics = CaptureDiagnostics()
    private var sources: [ObjectIdentifier: CaptureSource] = [:]
    private var automaticRouter: AutomaticMicrophoneRouter?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(AutomaticMicrophoneRouter.sampleRate), channels: 1, interleaved: false)!
    var currentLevel: Float { lock.lock(); defer { lock.unlock() }; return level }
    var currentSamples: [Float] { lock.lock(); defer { lock.unlock() }; return samples }

    @discardableResult
    func start(deviceUID: String) throws -> String {
        if session != nil { _ = stop() }
        let defaultDevice = AVCaptureDevice.default(for: .audio)
        if deviceUID == Self.automaticDeviceUID {
            var devices = AudioDevices.devices(automatic: true).compactMap { uid, _ in
                Self.availableDevice(AVCaptureDevice(uniqueID: uid))
            }
            if let preferred = devices.firstIndex(where: { $0.uniqueID == defaultDevice?.uniqueID }) {
                devices.swapAt(0, preferred)
            }
            guard !devices.isEmpty else {
                throw NSError(domain: "VoiceBuddy", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "No physical microphone is available for automatic detection."
                ])
            }
            do {
                return try startCapture(devices: devices, automatic: true)
            } catch {
                guard devices.count > 1, let fallback = devices.first else { throw error }
                DiagnosticLog.shared.record("recording.automatic_microphone_unavailable fallback_to_primary=true")
                return try startCapture(devices: [fallback], automatic: false)
            }
        }
        let selected = deviceUID.isEmpty ? nil : Self.availableDevice(AVCaptureDevice(uniqueID: deviceUID))
        if !deviceUID.isEmpty && selected == nil {
            DiagnosticLog.shared.record("recording.selected_microphone_unavailable fallback_to_default=\(defaultDevice != nil)")
        }
        let devices = [selected ?? Self.availableDevice(defaultDevice)].compactMap { $0 }
        return try startCapture(devices: devices, automatic: false)
    }

    private static func availableDevice(_ device: AVCaptureDevice?) -> AVCaptureDevice? {
        guard let device, device.hasMediaType(.audio), device.isConnected else { return nil }
        return device
    }

    private func startCapture(devices: [AVCaptureDevice], automatic: Bool) throws -> String {
        guard !devices.isEmpty else {
            throw NSError(domain: "VoiceBuddy", code: 1, userInfo: [NSLocalizedDescriptionKey: "Selected microphone is unavailable."])
        }
        let session = AVCaptureSession()
        var primary: AVCaptureDevice?
        var configured: [ObjectIdentifier: CaptureSource] = [:]
        session.beginConfiguration()
        for device in devices {
            do {
                let output = try addSource(device, to: session)
                configured[ObjectIdentifier(output)] = CaptureSource(device: device)
                if primary == nil { primary = device }
            } catch {
                if !automatic {
                    session.commitConfiguration()
                    throw error
                }
                DiagnosticLog.shared.record("recording.microphone_configuration_failed name=\(device.localizedName.debugDescription)")
            }
        }
        session.commitConfiguration()
        guard let primary else { throw Self.configurationError() }
        lock.lock(); samples = []; level = 0; diagnostics = CaptureDiagnostics(); lock.unlock()
        sources = configured
        automaticRouter = configured.count > 1
            ? AutomaticMicrophoneRouter(preferredUID: primary.uniqueID, sourceUIDs: Set(configured.values.map { $0.device.uniqueID }))
            : nil
        self.session = session
        session.startRunning()
        guard session.isRunning else {
            _ = stop()
            throw Self.configurationError()
        }
        DiagnosticLog.shared.record("recording.capture_session automatic=\(automatic) input_count=\(configured.count)")
        return primary.localizedName
    }

    private func addSource(_ device: AVCaptureDevice, to session: AVCaptureSession) throws -> AVCaptureAudioDataOutput {
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw Self.configurationError()
        }
        session.addInputWithNoConnections(input)
        session.addOutputWithNoConnections(output)
        let connection = AVCaptureConnection(inputPorts: input.ports, output: output)
        guard session.canAddConnection(connection) else {
            session.removeOutput(output)
            session.removeInput(input)
            throw Self.configurationError()
        }
        session.addConnection(connection)
        output.setSampleBufferDelegate(self, queue: captureQueue)
        return output
    }

    private static func configurationError() -> NSError {
        NSError(domain: "VoiceBuddy", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unable to configure microphone."])
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let source = sources[ObjectIdentifier(output)],
              let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let format = AVAudioFormat(streamDescription: asbd) else { return }
        if source.format != format {
            source.format = format
            source.converter = AVAudioConverter(from: format, to: target)
            DiagnosticLog.shared.record("recording.format sample_rate=\(format.sampleRate) channels=\(format.channelCount)")
        }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        var allocated = false
        var conversionFailed = false
        var conversionErrorCode: Int?
        var outputFrames = 0
        defer {
            lock.lock()
            diagnostics.record(inputFrames: Int(frames), outputFrames: outputFrames, allocated: allocated, conversionFailed: conversionFailed, errorCode: conversionErrorCode)
            lock.unlock()
        }
        guard let converter = source.converter, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList) == noErr else {
            conversionFailed = true; return
        }
        let capacity = AVAudioFrameCount(ceil(Double(frames) * target.sampleRate / format.sampleRate) + 64)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        allocated = true
        var consumed = false; var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, flag in
            if consumed { flag.pointee = .noDataNow; return nil }
            consumed = true; flag.pointee = .haveData; return buffer
        }
        guard status != .error, let data = out.floatChannelData?[0] else {
            conversionFailed = true; conversionErrorCode = error?.code; return
        }
        outputFrames = Int(out.frameLength)
        let audio = UnsafeBufferPointer(start: data, count: outputFrames)
        if automaticRouter != nil {
            let timestamp = CMTimeConvertScale(sampleBuffer.presentationTimeStamp, timescale: Int32(AutomaticMicrophoneRouter.sampleRate), method: .roundHalfAwayFromZero)
            if timestamp.isNumeric,
               let segments = automaticRouter?.append(audio, from: source.device.uniqueID, at: Int(timestamp.value)) {
                append(segments)
            }
        } else {
            append(audio)
        }
    }

    private func append(_ segments: [AutomaticMicrophoneRouter.Segment]) {
        for segment in segments {
            if segment.changedSource, let source = sources.values.first(where: { $0.device.uniqueID == segment.uid }) {
                DiagnosticLog.shared.record("recording.microphone_switched name=\(source.device.localizedName.debugDescription)")
            }
            segment.samples.withUnsafeBufferPointer { append($0) }
        }
    }

    private func append(_ audio: UnsafeBufferPointer<Float>) {
        var rms: Float = 0
        if let base = audio.baseAddress, !audio.isEmpty {
            vDSP_rmsqv(base, 1, &rms, vDSP_Length(audio.count))
        }
        lock.lock(); samples.append(contentsOf: audio); level = rms; lock.unlock()
    }

    func stop() -> (samples: [Float], diagnostics: CaptureDiagnostics) {
        session?.stopRunning()
        captureQueue.sync {
            if let remaining = automaticRouter?.finish() { append(remaining) }
            automaticRouter = nil
            sources = [:]
        }
        for output in session?.outputs ?? [] {
            (output as? AVCaptureAudioDataOutput)?.setSampleBufferDelegate(nil, queue: nil)
        }
        session = nil
        lock.lock(); defer { lock.unlock() }
        let result = (samples, diagnostics)
        samples = []; level = 0
        return result
    }
}

enum AudioDevices {
    static func devices(automatic: Bool = false) -> [(String, String)] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            if automatic {
                var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                var transport: UInt32 = 0
                var size = UInt32(MemoryLayout<UInt32>.size)
                guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &transport) == noErr,
                      supportsAutomaticCapture(transportType: transport) else { return nil }
            }
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 else { return nil }
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: MemoryLayout<AudioBufferList>.alignment); defer { buffer.deallocate() }
            guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, buffer) == noErr,
                  UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self)).contains(where: { $0.mNumberChannels > 0 }),
                  let uid = property(id, kAudioDevicePropertyDeviceUID), let name = property(id, kAudioObjectPropertyName) else { return nil }
            return (uid, name)
        }
    }

    // Only known hardware transports enter automatic capture. This also keeps aggregate
    // devices from opening the same physical inputs as their individual members.
    static func supportsAutomaticCapture(transportType: UInt32) -> Bool {
        switch transportType {
        case kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB,
             kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
             kAudioDeviceTransportTypePCI, kAudioDeviceTransportTypeFireWire,
             kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeAVB,
             kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort,
             kAudioDeviceTransportTypeContinuityCaptureWired,
             kAudioDeviceTransportTypeContinuityCaptureWireless:
            return true
        default:
            return false
        }
    }

    static func id(for uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.first { property($0, kAudioDevicePropertyDeviceUID) == uid }
    }
    private static func property(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var unmanaged: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        if AudioObjectGetPropertyData(id, &a, 0, nil, &size, &unmanaged) == noErr, let unmanaged {
            return unmanaged.takeRetainedValue() as String
        }
        return nil
    }
}
