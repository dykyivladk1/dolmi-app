import AVFoundation

/// Records the microphone as PCM16 24 kHz mono and plays the translation into the headphones.
/// Used from the main thread; only the microphone tap runs on the audio thread.
final class AudioIO {
    static let sampleRate = 24_000.0

    /// A block of microphone audio and its loudness from 0 to 1. Called on the main queue.
    var onInput: ((Data, Float) -> Void)?

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var queued = 0
    private var generation = 0

    private let wireFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate,
                                           channels: 1, interleaved: true)!
    private let playFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                           channels: 1, interleaved: false)!

    /// True while translated speech is still waiting to be played.
    var isPlaying: Bool { queued > 0 }

    /// - Parameter useHeadsetMic: record through the headphones instead of the phone.
    ///   Bluetooth headphones then switch to call quality.
    static func activateSession(useHeadsetMic: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        // Without the hands-free option Bluetooth headphones stay in high quality and the phone's mic records.
        let options: AVAudioSession.CategoryOptions = useHeadsetMic
            ? [.allowBluetoothHFP, .allowBluetoothA2DP]
            : [.allowBluetoothA2DP]
        try session.setCategory(.playAndRecord, mode: .default, options: options)
        try session.setActive(true)

        let wanted: [AVAudioSession.Port] = useHeadsetMic ? [.bluetoothHFP, .headsetMic, .usbAudio] : [.builtInMic]
        if let input = session.availableInputs?.first(where: { wanted.contains($0.portType) }) {
            try session.setPreferredInput(input)
        }
    }

    static func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    static var headphonesConnected: Bool {
        let headphones: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { headphones.contains($0.portType) }
    }

    func start() throws {
        stop()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)

        let input = engine.inputNode
        let hardware = input.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              let converter = AVAudioConverter(from: hardware, to: wireFormat) else {
            throw NSError(domain: "AudioIO", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Микрофон недоступен"])
        }

        let wireFormat = self.wireFormat
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(hardware.sampleRate / 10), format: hardware) { [weak self] buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * wireFormat.sampleRate / hardware.sampleRate) + 32
            guard let output = AVAudioPCMBuffer(pcmFormat: wireFormat, frameCapacity: capacity) else { return }
            var consumed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if consumed {
                    status.pointee = .noDataNow
                    return nil
                }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return }
            let count = Int(output.frameLength)
            var sum: Float = 0
            for i in 0..<count {
                let value = Float(samples[i]) / 32768
                sum += value * value
            }
            let level = min(1, (sum / Float(count)).squareRoot() * 8)
            let data = Data(bytes: samples, count: count * MemoryLayout<Int16>.size)
            DispatchQueue.main.async { self?.onInput?(data, level) }
        }

        engine.prepare()
        try engine.start()
        player.play()
        self.engine = engine
        self.player = player
    }

    func play(_ pcm: Data) {
        guard let engine, engine.isRunning, let player else { return }
        let count = pcm.count / MemoryLayout<Int16>.size
        guard count > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(count)),
              let output = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        pcm.withUnsafeBytes { raw in
            for i in 0..<count {
                let sample = raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)
                output[i] = Float(Int16(littleEndian: sample)) / 32768
            }
        }
        // The server also streams the pauses. When playback lags behind (slow network, a burst of audio),
        // silent blocks are left out so the translation catches up instead of drifting further back.
        if queued >= 2 && (0..<count).allSatisfy({ abs(output[$0]) < 0.004 }) { return }
        queued += 1
        let current = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.queued -= 1
            }
        }
        if !player.isPlaying { player.play() }
    }

    func stop() {
        generation += 1
        queued = 0
        engine?.inputNode.removeTap(onBus: 0)
        player?.stop()
        engine?.stop()
        engine = nil
        player = nil
    }
}
