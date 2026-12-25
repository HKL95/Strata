import Foundation
import AudioToolbox

/// Original short navigation cues; system sound playback does not replace a guest audio session.
@MainActor final class LiveBoardNavigationAudio: ObservableObject {
    enum Cue: String {
        case move, select, back
        /// (start frequency, end frequency, seconds)
        fileprivate var shape: (Double, Double, Double) {
            switch self {
            case .move: return (1900, 1300, 0.035)
            case .select: return (880, 1760, 0.11)
            case .back: return (900, 450, 0.09)
            }
        }
    }
    /// Shared and never disposed, so a cue still finishes when the screen that played it goes away.
    private static var sounds: [Cue: SystemSoundID] = [:]
    private var lastPlay: [Cue: Date] = [:]

    func play(_ cue: Cue = .move) {
        guard Date().timeIntervalSince(lastPlay[cue] ?? .distantPast) > 0.06 else { return }
        lastPlay[cue] = Date()
        if let sound = Self.sounds[cue] ?? Self.load(cue) { AudioServicesPlaySystemSound(sound) }
    }
    func stop() {}

    private static func load(_ cue: Cue) -> SystemSoundID? {
        let (from, to, seconds) = cue.shape
        let rate = 44100.0, count = Int(rate * seconds)
        var pcm = Data()
        var phase = 0.0
        for index in 0..<count {
            let progress = Double(index) / Double(count)
            phase += 2 * Double.pi * (from + (to - from) * progress) / rate
            // Fast attack and exponential decay give a crisp click.
            let envelope = min(1, Double(index) / 40) * exp(-progress * 5) * (1 - progress)
            var value = Int16(sin(phase) * envelope * 14000).littleEndian
            withUnsafeBytes(of: &value) { pcm.append(contentsOf: $0) }
        }
        var data = Data("RIFF".utf8)
        func u32(_ value: UInt32) { var x = value.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { var x = value.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        u32(UInt32(36 + pcm.count)); data.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16); data.append(Data("data".utf8)); u32(UInt32(pcm.count)); data.append(pcm)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Strata-Cue-\(cue.rawValue).wav")
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &sound) == kAudioServicesNoError else { return nil }
        sounds[cue] = sound
        return sound
    }
}
