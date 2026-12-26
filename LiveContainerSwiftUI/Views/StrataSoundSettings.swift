import SwiftUI
import UniformTypeIdentifiers

/// Sound style picker, plus one importable file per action for the custom style.
struct StrataSoundSettings: View {
    @AppStorage(LiveBoardNavigationAudio.styleKey, store: LCUtils.appGroupUserDefault) private var style = LiveBoardNavigationAudio.Style.click.rawValue
    @StateObject private var audio = LiveBoardNavigationAudio()
    @State private var importing: LiveBoardNavigationAudio.Cue?
    @State private var showingImporter = false
    @State private var failure: String?
    @State private var revision = 0

    var body: some View {
        StrataPicker("Sound style", selection: $style, options: LiveBoardNavigationAudio.Style.allCases.map(\.rawValue)) { LiveBoardNavigationAudio.Style(rawValue: $0)?.title ?? $0 }
        .onChange(of: style) { _ in audio.play(.select) }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.audio]) { result in
            guard let cue = importing else { return }
            do { try LiveBoardNavigationAudio.importCustom(try result.get(), for: cue); revision += 1; audio.play(cue) }
            catch { failure = error.localizedDescription }
        }
        .alert("Sound", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        if style == LiveBoardNavigationAudio.Style.custom.rawValue {
            ForEach(LiveBoardNavigationAudio.Cue.allCases, id: \.rawValue) { cue in
                let imported = revision >= 0 && FileManager.default.fileExists(atPath: LiveBoardNavigationAudio.customURL(cue).path)
                HStack {
                    Button("\(cue.title): \(imported ? "Replace sound" : "Choose sound")") { importing = cue; showingImporter = true }
                    Spacer()
                    if imported {
                        Button { LiveBoardNavigationAudio.removeCustom(cue); revision += 1 } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Remove \(cue.title) sound")
                    }
                }.buttonStyle(StrataFocusStyle(base: BorderlessButtonStyle()))
            }
        }
    }
}

/// Whether Strata's sounds obey the iPhone's silent mode.
struct StrataSoundModeToggle: View {
    @AppStorage(StrataAudio.silentKey, store: LCUtils.appGroupUserDefault) private var followsSilentMode = false
    var body: some View {
        Toggle(isOn: Binding(get: { !followsSilentMode }, set: { followsSilentMode = !$0 })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Always play sound")
                Text(followsSilentMode ? "Off: follows your iPhone’s silent mode" : "On: plays even in silent mode").font(.caption).foregroundStyle(.secondary)
            }
        }.accessibilityIdentifier("sound.mode")
    }
}
