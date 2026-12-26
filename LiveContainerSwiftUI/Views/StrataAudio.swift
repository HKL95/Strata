import AVFoundation
import SwiftUI

/// Plays Strata's clicks and game previews as ordinary media. System sounds, used before, are muted by silent
/// mode, follow the ringer volume, and only ever come from the iPhone's own speaker.
final class StrataAudio: @unchecked Sendable {
    static let shared = StrataAudio()
    static let silentKey = "StrataSoundsRespectSilent"
    /// Starting playback can take a few milliseconds, so it never happens on the main thread.
    private let queue = DispatchQueue(label: "strata.audio", qos: .userInteractive)
    private var cues: [String: AVAudioPlayer] = [:]
    private var preview: AVAudioPlayer?
    private var previewToken = 0
    private var ready = false

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.ready = false }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.ready = false; self?.cues = [:]; self?.preview = nil }
        }
    }
    /// Always mixes, so music and Bluetooth speakers are left alone. Turned on once and never switched off again.
    private func activate() {
        let session = AVAudioSession.sharedInstance()
        let respectSilent = LCUtils.appGroupUserDefault.bool(forKey: Self.silentKey)
        let category: AVAudioSession.Category = respectSilent ? .ambient : .playback
        guard !ready || session.category != category else { return }
        do {
            try session.setCategory(category, mode: .default, options: respectSilent ? [] : [.mixWithOthers])
            try session.setActive(true)
            ready = true
        } catch { NSLog("[Strata] sound session: %@", error.localizedDescription) }
    }
    func cue(_ id: String, load: @escaping () -> URL?) {
        queue.async { [self] in
            activate()
            if cues[id] == nil, let url = load() { cues[id] = try? AVAudioPlayer(contentsOf: url); cues[id]?.prepareToPlay() }
            guard let player = cues[id] else { return }
            player.currentTime = 0
            if !player.play() { ready = false; activate(); player.play() }
        }
    }
    func forget(_ id: String) { queue.async { self.cues[id] = nil } }

    func playPreview(_ url: URL) {
        queue.async { [self] in
            previewToken += 1
            let token = previewToken
            activate()
            preview?.stop()
            guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
            preview = player
            player.volume = 0
            guard player.play() else { ready = false; return }
            player.setVolume(0.6, fadeDuration: 0.5)
            // Long tracks fade out after half a minute.
            queue.asyncAfter(deadline: .now() + 30) { if self.previewToken == token { self.fade() } }
        }
    }
    func stopPreview() { queue.async { self.previewToken += 1; self.fade() } }
    private func fade() {
        guard let player = preview else { return }
        preview = nil
        player.setVolume(0, fadeDuration: 0.25)
        queue.asyncAfter(deadline: .now() + 0.3) { player.stop() }
    }
}

/// A sound of the user's choice for each game, played when the game is highlighted.
@MainActor final class StrataGameSounds: ObservableObject {
    static let shared = StrataGameSounds()
    static let enabledKey = "StrataGamePreviewSounds"
    private static let mapKey = "StrataGamePreviews"
    @Published private(set) var revision = 0
    private var waiting: Task<Void, Never>?
    private var map: [String: String] {
        get { LCUtils.appGroupUserDefault.dictionary(forKey: Self.mapKey) as? [String: String] ?? [:] }
        set { LCUtils.appGroupUserDefault.set(newValue, forKey: Self.mapKey) }
    }
    private var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds/Games", isDirectory: true)
    }
    func url(_ key: String) -> URL? {
        guard let name = map[key] else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func set(_ source: URL, for key: String) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let size = (try source.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size <= 50 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        // Refuse a file that can't be played, instead of staying silent later.
        _ = try AVAudioPlayer(contentsOf: source)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = LiveBoardArtworkFiles.filename(key: key, ext: source.pathExtension.isEmpty ? "m4a" : source.pathExtension)
        try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name))
        remove(key)
        map[key] = name; revision += 1
    }
    func remove(_ key: String) {
        if let old = map[key] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) }
        map[key] = nil; revision += 1
    }
    /// Waits until the selection settles, so quick browsing stays quiet.
    func highlight(_ key: String?) {
        waiting?.cancel()
        StrataAudio.shared.stopPreview()
        guard LCUtils.appGroupUserDefault.object(forKey: Self.enabledKey) as? Bool ?? true, let key, let url = url(key) else { return }
        waiting = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            StrataAudio.shared.playPreview(url)
        }
    }
    func stop() { waiting?.cancel(); StrataAudio.shared.stopPreview() }
}

extension View {
    /// Plays the highlighted game's sound while `active`.
    func strataGamePreview(_ key: String?, active: Bool) -> some View { modifier(StrataGamePreview(key: key, active: active)) }
}
private struct StrataGamePreview: ViewModifier {
    let key: String?
    let active: Bool
    func body(content: Content) -> some View {
        content
            .onAppear { update(active) }
            .onDisappear { StrataGameSounds.shared.stop() }
            .onChange(of: key) { _ in update(active) }
            .onChange(of: active) { update($0) }
            .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.pauseNotification)) { _ in StrataGameSounds.shared.stop() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in StrataGameSounds.shared.stop() }
    }
    private func update(_ active: Bool) { if active { StrataGameSounds.shared.highlight(key) } else { StrataGameSounds.shared.stop() } }
}
