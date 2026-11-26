// Runs the app's own TranslationClient on the Mac: sends a recording in real time and saves the translation.
//
//   say -v Anna -o german.wav --data-format=LEI16@24000 "Guten Tag, wie geht es Ihnen?"
//   swiftc -o check ../../Sources/TranslationClient.swift main.swift
//   OPENAI_API_KEY=… ./check german.wav russian.pcm
//
// It costs a few cents (OpenAI bills per minute of audio).
import AVFoundation
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3, let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty else {
    print("usage: OPENAI_API_KEY=… check input.wav output.pcm")
    exit(2)
}

// The input has to be PCM16, mono, 24 kHz.
let file = try AVAudioFile(forReading: URL(fileURLWithPath: arguments[1]), commonFormat: .pcmFormatInt16, interleaved: true)
guard file.processingFormat.sampleRate == 24_000, file.processingFormat.channelCount == 1,
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
    print("the input must be mono 24 kHz")
    exit(2)
}
try file.read(into: buffer)
var input = Data(bytes: buffer.int16ChannelData![0], count: Int(buffer.frameLength) * 2)
let spoken = Double(buffer.frameLength) / 24_000
input.append(Data(count: 24_000 * 2 * 8))        // silence, so the last sentence is translated

let block = 4_800                                // 0.1 s
var offset = 0
var output = Data()
var russian = ""
var german = ""
var firstSound: Double?
var start = Date()
let client = TranslationClient(apiKey: key, language: "ru", transcribeSource: true)

client.onEvent = { event in
    switch event {
    case .ready:
        print("ready")
        start = Date()
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
            guard offset < input.count else {
                timer.invalidate()
                client.finish()
                return
            }
            client.send(audio: input.subdata(in: offset..<min(offset + block, input.count)))
            offset += block
        }
    case .audio(let pcm):
        let loud = pcm.withUnsafeBytes { $0.bindMemory(to: Int16.self).contains { abs(Int($0)) > 400 } }
        if loud && firstSound == nil { firstSound = Date().timeIntervalSince(start) }
        output.append(pcm)
    case .translated(let text): russian += text
    case .heard(let text): german += text
    case .warning(let message): print("warning: \(message)")
    case .closed(let failure):
        if let failure { print("failed: \(failure.message)") }
        try? output.write(to: URL(fileURLWithPath: arguments[2]))
        print("german : \(german)")
        print("russian: \(russian)")
        print(String(format: "input speech %.1f s, translated audio %.1f s, first Russian sound after %@",
                     spoken, Double(output.count) / 48_000,
                     firstSound.map { String(format: "%.1f s", $0) } ?? "never"))
        exit(failure == nil && !russian.isEmpty && firstSound != nil ? 0 : 1)
    }
}
client.connect()
Timer.scheduledTimer(withTimeInterval: 90, repeats: false) { _ in
    print("timed out")
    exit(1)
}
RunLoop.main.run()
