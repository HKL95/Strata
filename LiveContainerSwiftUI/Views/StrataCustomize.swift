import SwiftUI

// MARK: Home name

/// A name shown on the launcher, with a finish and an animation.
struct StrataHomeName: Codable, Equatable {
    enum Font: String, Codable, CaseIterable { case modern, rounded, serif, mono }
    enum Finish: String, Codable, CaseIterable { case white, gold, chrome, neon, sunset, ice }
    enum Motion: String, Codable, CaseIterable { case none, shimmer, glow, wave }
    var text = ""
    var font: Font = .modern
    var finish: Finish = .white
    var motion: Motion = .shimmer
    static let key = "StrataHomeName"
    static func decode(_ text: String) -> StrataHomeName { (try? JSONDecoder().decode(Self.self, from: Data(text.utf8))) ?? .init() }
    var encoded: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    var colors: [Color] {
        switch finish {
        case .white: return [.white, .white.opacity(0.85)]
        case .gold: return [Color(red: 1, green: 0.93, blue: 0.70), Color(red: 0.93, green: 0.70, blue: 0.32), Color(red: 0.74, green: 0.50, blue: 0.18)]
        case .chrome: return [.white, Color(white: 0.62), Color(white: 0.92), Color(white: 0.5)]
        case .neon: return [Color(red: 0.45, green: 1, blue: 0.95), Color(red: 0.35, green: 0.65, blue: 1)]
        case .sunset: return [Color(red: 1, green: 0.82, blue: 0.45), Color(red: 1, green: 0.42, blue: 0.45), Color(red: 0.75, green: 0.35, blue: 0.95)]
        case .ice: return [Color(red: 0.88, green: 0.97, blue: 1), Color(red: 0.55, green: 0.80, blue: 1)]
        }
    }
    func uiFont(_ size: CGFloat) -> SwiftUI.Font {
        switch font {
        case .modern: return .system(size: size, weight: .semibold)
        case .rounded: return .system(size: size, weight: .bold, design: .rounded)
        case .serif: return .system(size: size, weight: .semibold, design: .serif)
        case .mono: return .system(size: size, weight: .semibold, design: .monospaced)
        }
    }
}

struct StrataHomeNameView: View {
    let name: StrataHomeName
    var size: CGFloat = 22
    var playing = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if name.motion == .none || reduceMotion || !playing { styled(nil) }
        else { TimelineView(.animation(minimumInterval: 1 / 30)) { styled($0.date.timeIntervalSinceReferenceDate) } }
    }
    private func styled(_ time: Double?) -> some View {
        let seconds = time ?? 0
        let pulse: Double = 0.5 + 0.5 * sin(seconds * 2)
        let glow: Double = name.motion == .glow && time != nil ? pulse : 0.4
        let shining = name.finish == .neon || name.motion == .glow
        let halo = name.colors[0].opacity(shining ? 0.75 * glow : 0)
        return letters(time)
            .foregroundStyle(LinearGradient(colors: name.colors, startPoint: .top, endPoint: .bottom))
            .overlay { if name.motion == .shimmer, time != nil { shine(seconds) } }
            .shadow(color: halo, radius: CGFloat(4 + 8 * glow))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .lineLimit(1).fixedSize()
            .accessibilityElement(children: .ignore).accessibilityLabel(name.text)
    }
    @ViewBuilder private func letters(_ time: Double?) -> some View {
        if name.motion == .wave, let time {
            HStack(spacing: 0) {
                ForEach(Array(name.text.enumerated()), id: \.offset) { index, letter in
                    Text(String(letter)).font(name.uiFont(size)).offset(y: lift(index, time))
                }
            }
        } else { Text(name.text).font(name.uiFont(size)) }
    }
    private func lift(_ index: Int, _ time: Double) -> CGFloat {
        let phase: Double = time * 2.6 - Double(index) * 0.55
        return size * 0.1 * CGFloat(sin(phase))
    }
    /// A highlight that sweeps across the letters every few seconds.
    private func shine(_ time: Double) -> some View {
        let progress: Double = (time / 3.2).truncatingRemainder(dividingBy: 1) * 2 - 0.5
        let stops: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .white.opacity(0.9), location: 0.5), .init(color: .clear, location: 1)]
        return LinearGradient(stops: stops, startPoint: UnitPoint(x: progress - 0.25, y: 0.3), endPoint: UnitPoint(x: progress + 0.25, y: 0.7))
            .mask(Text(name.text).font(name.uiFont(size)).fixedSize())
            .blendMode(.plusLighter)
    }
}

struct StrataHomeNameEditor: View {
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var saved = ""
    private var name: StrataHomeName { StrataHomeName.decode(saved) }
    private func binding<Value>(_ path: WritableKeyPath<StrataHomeName, Value>) -> Binding<Value> {
        Binding(get: { name[keyPath: path] }, set: { value in var next = name; next[keyPath: path] = value; saved = next.encoded })
    }
    var body: some View {
        Form {
            Section {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.16), .black], startPoint: .top, endPoint: .bottom)
                    if name.text.isEmpty { Text("Your name appears here").foregroundStyle(.secondary) }
                    else { StrataHomeNameView(name: name, size: 30).minimumScaleFactor(0.5) }
                }.frame(height: 120).listRowInsets(EdgeInsets())
                TextField("e.g. Alex’s Arcade", text: Binding(get: { name.text }, set: { var next = name; next.text = String($0.prefix(32)); saved = next.encoded }))
                    .submitLabel(.done)
            } footer: { Text("Leave it empty to show no name.") }
            Section("Style") {
                StrataPicker("Font", selection: binding(\.font), options: StrataHomeName.Font.allCases) { $0.rawValue.capitalized }
                StrataPicker("Finish", selection: binding(\.finish), options: StrataHomeName.Finish.allCases) { $0.rawValue.capitalized }
                StrataPicker("Animation", selection: binding(\.motion), options: StrataHomeName.Motion.allCases) { $0.rawValue.capitalized }
            }
        }.navigationTitle("Home name").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Background effect

/// Edits the common background, or one game's own when `app` is given.
struct StrataLookEditor: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    @ObservedObject private var looks = StrataLooks.shared
    @AppStorage(StrataArtworkTransition.key, store: LCUtils.appGroupUserDefault) private var transition = StrataArtworkTransition.fade
    private var key: String? { app.map(liveBoardAppKey) }
    private var look: StrataLook { looks.look(for: key) }
    private var follows: Bool { key.map { looks.own($0) == nil } ?? false }
    private func change(_ edit: (inout StrataLook) -> Void) { var next = look; edit(&next); looks.set(next, for: key) }

    var body: some View {
        Form {
            Section { preview.frame(height: 190).listRowInsets(EdgeInsets()) }
            if let key {
                Section { Toggle("Same as other games", isOn: Binding(get: { follows }, set: { looks.set($0 ? nil : looks.common, for: key) })) }
            }
            if !follows {
                Section("Effect") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                        ForEach(StrataLook.Style.allCases) { style in styleTile(style) }
                    }.padding(.vertical, 6)
                }
                if look.style != .artwork {
                    Section("Colours") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 10)], spacing: 12) {
                            ForEach(StrataLook.Palette.allCases) { palette in swatch(palette) }
                        }.padding(.vertical, 6)
                    }
                    Section("Movement") {
                        Picker("Movement", selection: Binding(get: { look.motion }, set: { value in change { $0.motion = value } })) {
                            ForEach(StrataLook.Motion.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    Section { Slider(value: Binding(get: { look.artwork }, set: { value in change { $0.artwork = value } }), in: 0...1) } header: { Text("Game artwork showing through") } footer: { Text("Used in Cinematic and Big Picture, for games with their own background picture.") }
                }
            }
            if app == nil {
                Section("When you change game, the picture") {
                    Picker("Transition", selection: $transition) { ForEach(StrataArtworkTransition.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                        .pickerStyle(.segmented)
                }
            }
        }
        .navigationTitle(app == nil ? "Background" : "Background effect").navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var preview: some View {
        if look.style == .artwork {
            ZStack {
                Color(white: 0.1)
                if let app, let image = artwork.image(for: liveBoardAppKey(app), kind: .background, mode: "cinematic") ?? LiveBoardIconStore.background(app, dark: false) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else { Label("Each game’s own picture", systemImage: "photo").foregroundStyle(.secondary) }
            }.frame(height: 190).clipped()
        } else { StrataBackdropView(look: look, colors: StrataLooks.colors(look, app: app, store: artwork)) }
    }
    private func styleTile(_ style: StrataLook.Style) -> some View {
        var sample = look; sample.style = style; sample.motion = .still
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { change { $0.style = style } } label: {
            VStack(spacing: 6) {
                ZStack {
                    if style == .artwork { Color(white: 0.2); Image(systemName: "photo").font(.title2) }
                    else { StrataBackdropView(look: sample, colors: StrataLooks.colors(sample, app: app, store: artwork)) }
                }.frame(height: 62).clipShape(shape)
                    .overlay(shape.strokeBorder(look.style == style ? Color.white : Color.white.opacity(0.12), lineWidth: look.style == style ? 2.5 : 1))
                Text(style.title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(look.style == style ? .isSelected : [])
    }
    private func swatch(_ palette: StrataLook.Palette) -> some View {
        let list = palette.colors.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
        let selected = look.palette == palette
        return Button { change { $0.palette = palette } } label: {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [list[2], list[1], list[0]], startPoint: .topLeading, endPoint: .bottomTrailing))
                    if palette == .game { Image(systemName: "gamecontroller.fill").font(.footnote) }
                }.frame(width: 40, height: 40).overlay(Circle().strokeBorder(.white, lineWidth: selected ? 2.5 : 0))
                Text(palette.title).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
            }.contentShape(Rectangle())
        }.buttonStyle(.strataPlain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// How one game's picture gives way to the next.
enum StrataArtworkTransition: String, CaseIterable {
    case fade, zoom, slide
    static let key = "StrataArtworkTransition"
    static var current: Self { Self(rawValue: LCUtils.appGroupUserDefault.string(forKey: key) ?? "") ?? .fade }
}

// MARK: Portrait and landscape interfaces

/// Which interface shows in each orientation. Off by default: one interface for both.
enum StrataInterfaceSplit {
    static let key = "StrataSplitInterfaces"
    static let portraitKey = "StrataPortraitMode"
    static let landscapeKey = "StrataLandscapeMode"
    static var isOn: Bool { LCUtils.appGroupUserDefault.bool(forKey: key) }
}
struct StrataInterfaceSplitSettings: View {
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false
    @AppStorage(StrataInterfaceSplit.portraitKey, store: LCUtils.appGroupUserDefault) private var portrait = ""
    @AppStorage(StrataInterfaceSplit.landscapeKey, store: LCUtils.appGroupUserDefault) private var landscape = ""
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    private let all = LiveBoardMode.allCases.map(\.rawValue)
    private func title(_ id: String) -> String { LiveBoardMode(rawValue: id)?.title ?? "Cinematic" }
    var body: some View {
        Toggle("Different in portrait and landscape", isOn: Binding(get: { split }, set: { on in
            if on {
                if portrait.isEmpty { portrait = mode }
                if landscape.isEmpty { landscape = mode == "ios" ? "cinematic" : mode }
                // Both can only appear if Strata is allowed to rotate.
                rotation = .automatic
            }
            split = on
        })).accessibilityIdentifier("interface.split")
        if split {
            StrataPicker("Portrait", selection: $portrait, options: all, name: title)
            // iOS Home is laid out for portrait only.
            StrataPicker("Landscape", selection: $landscape, options: all.filter { $0 != "ios" }, name: title)
            if rotation != .automatic { Text("Screen rotation is set to \(rotation.title), so only that interface appears.").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

// MARK: Customize panel

/// The one place to change how an interface looks. Everything rarely needed sits under Advanced.
struct StrataCustomizeView<Advanced: View>: View {
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    /// Starts arranging on screen, where the interface supports it.
    var arrange: (() -> Void)?
    @ViewBuilder let advanced: () -> Advanced
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var previews = true
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Form {
                if let arrange {
                    Section {
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: arrange) } label: {
                            Label("Arrange on screen", systemImage: "hand.draw.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
                        }.buttonStyle(.strataPlain).accessibilityIdentifier("customize.arrange")
                    } footer: { Text("Drag things where you want them and pinch to resize. Portrait and landscape are saved separately.") }
                }
                Section("Look") {
                    StrataPageLink { StrataLookEditor(app: nil, artwork: artwork) } label: { Label("Background for all games", systemImage: "drop.fill") }
                    if let app {
                        StrataPageLink { StrataLookEditor(app: app, artwork: artwork) } label: { Label("Only for \(LiveBoardAppCustomization.shared.name(app))", systemImage: "gamecontroller.fill").lineLimit(1) }
                    }
                    StrataPageLink { StrataHomeNameEditor() } label: { Label("Home name", systemImage: "textformat") }
                }
                Section("Interface") { StrataInterfaceSplitSettings() }
                Section("Sound") {
                    Toggle("Navigation sounds", isOn: $sounds)
                    Toggle("Game previews", isOn: $previews)
                }
                Section {
                    StrataPageLink {
                        Form { advanced(); Section { StrataRotationPicker(); if sounds { StrataSoundSettings() } } }
                            .navigationTitle("Advanced").navigationBarTitleDisplayMode(.inline)
                    } label: { Label("Advanced", systemImage: "slider.horizontal.3") }
                }
            }
            .navigationTitle("Customize").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}

// MARK: Controller menu

/// The Layout menu as a panel, for the controller's Menu button.
struct StrataMenuPanel: View {
    struct Item: Identifiable {
        let title: String
        let symbol: String
        let action: () -> Void
        var id: String { title }
    }
    let items: [Item]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            List(items) { item in
                Button {
                    dismiss()
                    // The next panel can only open once this one is gone.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item.action)
                } label: { Label(item.title, systemImage: item.symbol).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.strataPlain)
            }
            .navigationTitle("Menu").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}
