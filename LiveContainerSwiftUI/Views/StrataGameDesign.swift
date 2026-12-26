import SwiftUI
import AVFoundation

/// One of a game's pictures. Choosing one applies it to every interface that shows it.
enum StrataArtSlot: String, CaseIterable, Identifiable {
    case background, cover, portrait, icon
    /// The pictures "Reset pictures" clears.
    static let artwork: [Self] = [.background, .cover, .portrait]
    var id: String { rawValue }
    var title: String {
        switch self {
        case .background: return "Background"
        case .cover: return "Landscape cover"
        case .portrait: return "Portrait cover"
        case .icon: return "Icon"
        }
    }
    var guidance: String {
        switch self {
        case .background: return "Fills the screen behind the game in every interface. Wide pictures, videos and GIFs look best."
        case .cover: return "The game’s tile in every interface. Some tiles are square and some are wide, so keep the important part in the middle."
        case .portrait: return "The tall poster in Shelf and Big Picture. Optional: without it, they use the landscape cover."
        case .icon: return "The app icon in Strata, iOS Home included. Square pictures look best. A video or GIF becomes a still."
        }
    }
    var ratio: CGFloat {
        switch self {
        case .background, .cover: return 16 / 9
        case .portrait: return 0.68
        case .icon: return 1
        }
    }
    /// What to search the web for.
    var searchWords: String {
        switch self {
        case .background: return "game wallpaper"
        case .cover: return "game cover art"
        case .portrait: return "game poster"
        case .icon: return "game icon"
        }
    }
    private var kind: LiveBoardArtworkStore.Kind { self == .background ? .background : self == .portrait ? .portrait : .cover }

    @MainActor func image(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> UIImage? {
        switch self {
        case .icon: return LiveBoardIconStore.image(app, dark: false)
        case .background: return store.image(for: liveBoardAppKey(app), kind: kind)
        case .cover, .portrait: return store.tile(for: liveBoardAppKey(app), kind: kind)
        }
    }
    @MainActor func motion(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> URL? { self == .icon ? nil : store.motionURL(for: liveBoardAppKey(app), kind: kind) }
    @MainActor func isSet(_ app: LCAppModel, _ store: LiveBoardArtworkStore) -> Bool {
        self == .icon ? LiveBoardAppCustomization.shared.image(app) != nil : store.hasArtwork(for: liveBoardAppKey(app), kind: kind)
    }
    @MainActor func save(_ image: UIImage, _ app: LCAppModel, _ store: LiveBoardArtworkStore) throws {
        if self == .icon { try LiveBoardAppCustomization.shared.saveIcon(image, app: app) } else { try store.save(image, for: liveBoardAppKey(app), kind: kind) }
    }
    @MainActor func saveMotion(_ url: URL, _ app: LCAppModel, _ store: LiveBoardArtworkStore) throws {
        if self == .icon {
            guard let still = Self.firstFrame(url) else { throw CocoaError(.fileReadCorruptFile) }
            try save(still, app, store)
            return
        }
        let key = liveBoardAppKey(app)
        try store.saveMotion(url, for: key, kind: kind)
        // A video plays on its own, so an effect picked earlier for this game would hide it.
        if self == .background, let own = StrataLooks.shared.own(key), own.style != .artwork { StrataLooks.shared.set(nil, for: key) }
    }
    @MainActor func remove(_ app: LCAppModel, _ store: LiveBoardArtworkStore) {
        if self == .icon { LiveBoardAppCustomization.shared.resetIcon(app) } else { store.remove(for: liveBoardAppKey(app), kind: kind) }
    }
    private static func firstFrame(_ url: URL) -> UIImage? {
        if url.pathExtension.lowercased() == "gif" { return UIImage(contentsOfFile: url.path) }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        return (try? generator.copyCGImage(at: .zero, actualTime: nil)).map { UIImage(cgImage: $0) }
    }
}

/// Everything about how one game looks and sounds, in one place.
struct StrataGameDesign: View {
    let app: LCAppModel
    @ObservedObject var artwork: LiveBoardArtworkStore
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var sounds = StrataGameSounds.shared
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @State private var confirmingReset = false
    private var key: String { liveBoardAppKey(app) }
    private var links: Int { StrataGameLink.all(key).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                StrataDesignPreview(app: app, artwork: artwork)
                VStack(alignment: .leading, spacing: 12) {
                    heading("Pictures", "Set once, used in every interface. Tap one to change it.")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) { ForEach(StrataArtSlot.allCases) { slot in slotCard(slot) } }
                    StrataLinkBar(app: app, slot: nil, artwork: artwork)
                }
                VStack(alignment: .leading, spacing: 12) {
                    heading("Style", "Give this game its own mood.")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StrataDesignLink(title: "Background effect", detail: effectDetail, symbol: "drop.fill", tint: .cyan) { StrataLookEditor(app: app, artwork: artwork) }
                        StrataDesignLink(title: "Preview sound", detail: sounds.url(key) == nil ? "None" : "Added", symbol: "music.note", tint: .pink) { StrataPreviewSoundView(app: app) }
                        StrataDesignLink(title: "Name", detail: customization.name(app), symbol: "character.cursor.ibeam", tint: .orange) { StrataNameView(app: app) }
                        StrataDesignLink(title: "Discord & forums", detail: links == 0 ? "None" : links == 1 ? "1 link" : "\(links) links", symbol: "bubble.left.and.bubble.right.fill", tint: .indigo) { StrataCommunityView(app: app) }
                    }
                }
                resetButton
            }.padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .navigationTitle("Game Design")
    }
    private var effectDetail: String {
        guard let own = looks.own(key) else { return "Same as other games" }
        return own.style.title
    }
    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
    }
    private func slotCard(_ slot: StrataArtSlot) -> some View {
        StrataDesignPageButton { StrataArtSlotView(app: app, slot: slot, artwork: artwork) } label: {
            VStack(alignment: .leading, spacing: 8) {
                StrataSlotThumbnail(app: app, slot: slot, artwork: artwork).frame(maxWidth: .infinity).frame(height: 96)
                Text(slot.title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(state(slot)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(10).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
    private func state(_ slot: StrataArtSlot) -> String {
        if slot.motion(app, artwork) != nil { return "Video or GIF" }
        return slot.isSet(app, artwork) ? "Your picture" : "Automatic"
    }
    private var resetButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if confirmingReset { StrataArtSlot.artwork.forEach { $0.remove(app, artwork) }; confirmingReset = false } else { confirmingReset = true }
            } label: {
                Label(confirmingReset ? "Tap again to remove all three pictures" : "Reset pictures", systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.red.opacity(confirmingReset ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(!StrataArtSlot.artwork.contains { $0.isSet(app, artwork) })
            Text("Goes back to the automatic pictures. The effect, sound, name and icon stay.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// How the game appears in the launcher right now.
private struct StrataDesignPreview: View {
    let app: LCAppModel
    @ObservedObject var artwork: LiveBoardArtworkStore
    @ObservedObject private var looks = StrataLooks.shared
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Color.black.aspectRatio(16 / 9, contentMode: .fit)
            .overlay { background }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 12) {
                    StrataSlotThumbnail(app: app, slot: .cover, artwork: artwork).frame(width: 100, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PREVIEW").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(.white.opacity(0.7))
                        Text(customization.name(app)).font(.title3.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    }.shadow(color: .black.opacity(0.5), radius: 5)
                }.padding(16)
            }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.12)))
            .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var background: some View {
        let look = looks.backdrop(key, video: StrataArtSlot.background.motion(app, artwork) != nil)
        ZStack {
            if look.style != .artwork { StrataBackdropView(look: look, colors: StrataLooks.colors(look, app: app, store: artwork)) }
            if let video = StrataArtSlot.background.motion(app, artwork) {
                if look.style == .artwork { StrataMotionView(url: video, playing: true, maxPixels: 640).id(video) }
            } else if let image = StrataArtSlot.background.image(app, artwork) {
                fill(image).opacity(look.style == .artwork ? 1 : look.artwork)
            } else if look.style == .artwork, let image = LiveBoardIconStore.background(app, dark: false) { fill(image) }
        }
    }
    private func fill(_ image: UIImage) -> some View { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped() }
}

private struct StrataSlotThumbnail: View {
    let app: LCAppModel
    let slot: StrataArtSlot
    @ObservedObject var artwork: LiveBoardArtworkStore
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Color(white: 0.14).aspectRatio(slot.ratio, contentMode: .fit)
            .overlay {
                if let image = slot.image(app, artwork) { Image(uiImage: image).resizable().scaledToFill() }
                else if slot == .background, let image = LiveBoardIconStore.background(app, dark: false) { Image(uiImage: image).resizable().scaledToFill() }
                else { LiveBoardIconImage(app: app, dark: false).padding(slot == .icon ? 0 : 10) }
            }
            .clipShape(shape).overlay(shape.strokeBorder(.white.opacity(0.14)))
    }
}

/// A button that opens another page and works with a controller.
private struct StrataDesignPageButton<Page: View, Label: View>: View {
    @ViewBuilder let page: () -> Page
    @ViewBuilder let label: () -> Label
    @State private var open = false
    var body: some View {
        Button { open = true } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.strataPlain)
            .background(NavigationLink(isActive: $open) { page() } label: { EmptyView() }.hidden())
    }
}
private struct StrataDesignLink<Page: View>: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    @ViewBuilder let page: () -> Page
    var body: some View {
        StrataDesignPageButton(page: page) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(tint.gradientOrPlain, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
private extension Color {
    var gradientOrPlain: LinearGradient { LinearGradient(colors: [opacity(0.95), opacity(0.6)], startPoint: .top, endPoint: .bottom) }
}

/// Changes one picture: what it is for, how it looks now, and where to get another.
private struct StrataArtSlotView: View {
    let app: LCAppModel
    let slot: StrataArtSlot
    @ObservedObject var artwork: LiveBoardArtworkStore
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @State private var picking = false
    @State private var failure: String?
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                preview.frame(maxWidth: .infinity).frame(height: 230)
                Text(slot.guidance).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button { failure = nil; picking = true } label: { row("Choose from Photos", detail: "Picture, video or GIF", symbol: "photo.on.rectangle", tint: .green) }.buttonStyle(.strataPlain)
                    StrataDesignPageButton { StrataArtworkBrowser(app: app, slot: slot, artwork: artwork) } label: { row("Find online", detail: "Pictures, GIFs and videos by the game’s name", symbol: "magnifyingglass", tint: .blue) }
                    StrataLinkBar(app: app, slot: slot, artwork: artwork)
                    if slot.isSet(app, artwork) {
                        Button { slot.remove(app, artwork) } label: { row("Remove", detail: slot == .icon ? "Use the original icon" : "Use the automatic picture", symbol: "trash.fill", tint: .red) }.buttonStyle(.strataPlain)
                    }
                }
                if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            }.padding(18).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.07).ignoresSafeArea())
        .navigationTitle(slot.title)
        .sheet(isPresented: $picking) {
            StrataArtworkPicker { image, motion, error in
                do {
                    if let motion {
                        defer { try? FileManager.default.removeItem(at: motion) }
                        try slot.saveMotion(motion, app, artwork)
                    } else if let image { try slot.save(image, app, artwork) } else { failure = error }
                } catch { failure = error.localizedDescription }
                picking = false
            }
        }
    }
    @ViewBuilder private var preview: some View {
        if let video = slot.motion(app, artwork) {
            Color.black.aspectRatio(slot.ratio, contentMode: .fit).overlay { StrataMotionView(url: video, playing: true, maxPixels: 640).id(video) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else { StrataSlotThumbnail(app: app, slot: slot, artwork: artwork) }
    }
    private func row(_ title: String, detail: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 40, height: 40).background(tint.gradientOrPlain, in: Circle())
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.semibold)); Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.padding(12).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(Rectangle())
    }
}

/// The game menu, the same everywhere: Launch, Game Design, favorite, folder, settings.
enum StrataGameMenu {
    @MainActor static func items(_ app: LCAppModel, favorite: Bool, launch: @escaping () -> Void, design: @escaping () -> Void,
                                 toggleFavorite: @escaping () -> Void, settings: @escaping () -> Void) -> [StrataMenuPanel.Item] {
        var items: [StrataMenuPanel.Item] = [
            .init(title: "Launch", symbol: "play.fill", action: launch),
            .init(title: "Game Design", symbol: "paintpalette.fill", action: design),
            .init(title: favorite ? "Remove Favorite" : "Add Favorite", symbol: favorite ? "star.slash" : "star", action: toggleFavorite)]
        if StrataGameFolder.url(app) != nil { items.append(.init(title: "Open Game Folder", symbol: "folder") { StrataGameFolder.open(app) }) }
        items.append(.init(title: "App Settings", symbol: "gearshape", action: settings))
        return items
    }
}
