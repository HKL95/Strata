import Foundation
import AudioToolbox
import AVFoundation

/// Original short navigation cues; system sound playback does not replace a guest audio session.
@MainActor final class LiveBoardNavigationAudio: ObservableObject {
    enum Cue: String, CaseIterable {
        case move, select, back
        /// (start frequency, end frequency, seconds)
        fileprivate var shape: (Double, Double, Double) {
            switch self {
            case .move: return (1900, 1300, 0.035)
            case .select: return (880, 1760, 0.11)
            case .back: return (900, 450, 0.09)
            }
        }
        var title: String {
            switch self {
            case .move: return "Navigate"
            case .select: return "Select"
            case .back: return "Back"
            }
        }
    }
    enum Style: String, CaseIterable {
        case click, soft, pop, arcade, wood, chime, custom
        var title: String { self == .click ? "Classic click" : rawValue.capitalized }
        /// pitch multiplier, length multiplier, decay, loudness
        fileprivate var voice: (pitch: Double, length: Double, decay: Double, volume: Double) {
            switch self {
            case .click, .custom: return (1, 1, 5, 14000)
            case .soft: return (0.5, 1.6, 4, 8000)
            case .pop: return (0.35, 1.3, 6, 15000)
            case .arcade: return (0.6, 1.4, 2.5, 6000)
            case .wood: return (0.28, 1, 9, 17000)
            case .chime: return (1.1, 4, 4, 10000)
            }
        }
    }
    static let styleKey = "StrataSoundStyle"
    static var style: Style { Style(rawValue: LCUtils.appGroupUserDefault.string(forKey: styleKey) ?? "") ?? .click }

    /// Shared and never disposed with a screen, so a cue still finishes when the screen that played it goes away.
    private static var sounds: [String: SystemSoundID] = [:]
    private var lastPlay: [Cue: Date] = [:]

    func play(_ cue: Cue = .move) {
        guard Date().timeIntervalSince(lastPlay[cue] ?? .distantPast) > 0.06 else { return }
        lastPlay[cue] = Date()
        let style = Self.style
        if let sound = Self.sounds[style.rawValue + cue.rawValue] ?? Self.load(cue, style: style) { AudioServicesPlaySystemSound(sound) }
    }
    func stop() {}

    static func customURL(_ cue: Cue) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sounds", isDirectory: true).appendingPathComponent("\(cue.rawValue).wav")
    }
    /// Converts any audio file to a short PCM WAV, the form system sounds accept.
    static func importCustom(_ source: URL, for cue: Cue) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let frames = AVAudioFrameCount(min(input.length, AVAudioFramePosition(format.sampleRate * 1.5)))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { throw CocoaError(.fileReadCorruptFile) }
        try input.read(into: buffer, frameCount: frames)
        let target = customURL(cue)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        do {
            let output = try AVAudioFile(forWriting: temporary, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
            try output.write(from: buffer)
        }
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temporary, to: target)
        forget(cue)
    }
    static func removeCustom(_ cue: Cue) {
        try? FileManager.default.removeItem(at: customURL(cue))
        forget(cue)
    }
    private static func forget(_ cue: Cue) {
        if let sound = sounds.removeValue(forKey: Style.custom.rawValue + cue.rawValue) { AudioServicesDisposeSystemSoundID(sound) }
    }

    private static func load(_ cue: Cue, style: Style) -> SystemSoundID? {
        var url = customURL(cue)
        // A cue without an imported file falls back to the classic click.
        if style != .custom || !FileManager.default.fileExists(atPath: url.path) {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("Strata-Cue-\(style.rawValue)-\(cue.rawValue).wav")
            do { try synthesize(cue, style: style).write(to: url, options: .atomic) } catch { return nil }
        }
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &sound) == kAudioServicesNoError else { return nil }
        sounds[style.rawValue + cue.rawValue] = sound
        return sound
    }
    private static func synthesize(_ cue: Cue, style: Style) -> Data {
        let (from, to, seconds) = cue.shape
        let voice = style.voice
        let rate = 44100.0, count = Int(rate * seconds * voice.length)
        var pcm = Data()
        var phase = 0.0
        for index in 0..<count {
            let progress = Double(index) / Double(count)
            phase += 2 * Double.pi * (from + (to - from) * progress) * voice.pitch / rate
            var wave = sin(phase)
            if style == .arcade { wave = wave >= 0 ? 1 : -1 }
            if style == .wood { wave = asin(wave) * 2 / Double.pi }
            if style == .chime { wave = (wave + 0.4 * sin(phase * 2.01)) / 1.4 }
            // Fast attack and exponential decay give a crisp click.
            let envelope = min(1, Double(index) / 40) * exp(-progress * voice.decay) * (1 - progress)
            var value = Int16(wave * envelope * voice.volume).littleEndian
            withUnsafeBytes(of: &value) { pcm.append(contentsOf: $0) }
        }
        var data = Data("RIFF".utf8)
        func u32(_ value: UInt32) { var x = value.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { var x = value.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        u32(UInt32(36 + pcm.count)); data.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16); data.append(Data("data".utf8)); u32(UInt32(pcm.count)); data.append(pcm)
        return data
    }
}
