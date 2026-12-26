import SwiftUI

/// One of a game's pictures. Choosing one applies it to every interface that shows it.
enum StrataArtSlot: String, CaseIterable, Identifiable {
    case background, cover, portrait
    var id: String { rawValue }
    var title: String {
        switch self {
        case .background: return "Background"
        case .cover: return "Cover"
        case .portrait: return "Portrait cover"
        }
    }
    var guidance: String {
        switch self {
        case .background: return "Fills the whole screen behind the game in Cinematic and Big Picture. Wide pictures, videos and GIFs look best."
        case .cover: return "The game’s tile in Cinematic, Big Picture, Switchboard and Arcade. The middle of the picture always stays visible."
        case .portrait: return "The tall poster in Shelf and in Big Picture’s row. Pick a picture that is taller than it is wide."
        }
    }
    var ratio: CGFloat { self == .background ? 16 / 9 : self == .cover ? 1 : 0.68 }
    var kind: LiveBoardArtworkStore.Kind { self == .background ? .background : self == .cover ? .cover : .portrait }
    var modes: [String] { self == .background ? ["cinematic", "bigPicture"] : self == .cover ? ["cinematic", "bigPicture", "switchboard"] : ["bigPicture"] }

    @MainActor func image(_ key: String, _ store: LiveBoardArtworkStore) -> UIImage? {
        for mode in modes { if let image = store.image(for: key, kind: kind, mode: mode) { return image } }
        return nil
    }
    @MainActor func motion(_ key: String, _ store: LiveBoardArtworkStore) -> URL? {
        for mode in modes { if let url = store.motionURL(for: key, kind: kind, mode: mode) { return url } }
        return nil
    }
    @MainActor func isSet(_ key: String, _ store: LiveBoardArtworkStore) -> Bool { modes.contains { store.hasArtwork(for: key, kind: kind, mode: $0) } }
    @MainActor func save(_ image: UIImage, _ key: String, _ store: LiveBoardArtworkStore) throws {
        for mode in modes { try store.save(image, for: key, kind: kind, mode: mode) }
    }
    @MainActor func saveMotion(_ url: URL, _ key: String, _ store: LiveBoardArtworkStore) throws {
        for mode in modes { try store.saveMotion(url, for: key, kind: kind, mode: mode) }
        // A video plays on its own, so an effect picked earlier for this game would hide it.
        if self == .background, let own = StrataLooks.shared.own(key), own.style != .artwork { StrataLooks.shared.set(nil, for: key) }
    }
    @MainActor func remove(_ key: String, _ store: LiveBoardArtworkStore) { for mode in modes { store.remove(for: key, kind: kind, mode: mode) } }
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
                    heading("Pictures", "Tap one to change it, from Photos or the web.")
                    HStack(alignment: .top, spacing: 12) { ForEach(StrataArtSlot.allCases) { slot in slotCard(slot) } }
                }
                VStack(alignment: .leading, spacing: 12) {
                    heading("Style", "Give this game its own mood.")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        StrataDesignLink(title: "Background effect", detail: effectDetail, symbol: "drop.fill", tint: .cyan) { StrataLookEditor(app: app, artwork: artwork) }
                        StrataDesignLink(title: "Preview sound", detail: sounds.url(key) == nil ? "None" : "Added", symbol: "music.note", tint: .pink) { StrataPreviewSoundView(app: app) }
                        StrataDesignLink(title: "Name & icon", detail: customization.name(app), symbol: "character.cursor.ibeam", tint: .orange) { StrataNameIconView(app: app) }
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
        if slot.motion(key, artwork) != nil { return "Video or GIF" }
        return slot.isSet(key, artwork) ? "Your picture" : "Automatic"
    }
    private var resetButton: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if confirmingReset { StrataArtSlot.allCases.forEach { $0.remove(key, artwork) }; confirmingReset = false } else { confirmingReset = true }
            } label: {
                Label(confirmingReset ? "Tap again to remove all three pictures" : "Reset pictures", systemImage: "arrow.counterclockwise")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.red.opacity(confirmingReset ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.strataPlain).disabled(!StrataArtSlot.allCases.contains { $0.isSet(key, artwork) })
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
                    StrataSlotThumbnail(app: app, slot: .cover, artwork: artwork).frame(width: 64, height: 64)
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
        let look = looks.backdrop(key, video: StrataArtSlot.background.motion(key, artwork) != nil)
        ZStack {
            if look.style != .artwork { StrataBackdropView(look: look, colors: StrataLooks.colors(look, app: app, store: artwork)) }
            if let video = StrataArtSlot.background.motion(key, artwork) {
                if look.style == .artwork { StrataMotionView(url: video, playing: true, maxPixels: 640).id(video) }
            } else if let image = StrataArtSlot.background.image(key, artwork) {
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
                if let image = slot.image(liveBoardAppKey(app), artwork) { Image(uiImage: image).resizable().scaledToFill() }
                else if slot == .background, let image = LiveBoardIconStore.background(app, dark: false) { Image(uiImage: image).resizable().scaledToFill() }
                else { LiveBoardIconImage(app: app, dark: false).padding(slot == .portrait ? 8 : 0) }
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
    @State private var picking = false
    @State private var failure: String?
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                preview.frame(maxWidth: .infinity).frame(height: 230)
                Text(slot.guidance).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button { failure = nil; picking = true } label: { row("Choose from Photos", detail: "Picture, video or GIF", symbol: "photo.on.rectangle", tint: .green) }.buttonStyle(.strataPlain)
                    StrataDesignPageButton { StrataArtworkBrowser(app: app, slot: slot, artwork: artwork) } label: { row("Find online", detail: "Pictures, GIFs and videos by the game’s name", symbol: "magnifyingglass", tint: .blue) }
                    if slot.isSet(key, artwork) {
                        Button { slot.remove(key, artwork) } label: { row("Remove", detail: "Use the automatic picture", symbol: "trash.fill", tint: .red) }.buttonStyle(.strataPlain)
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
                        try slot.saveMotion(motion, key, artwork)
                    } else if let image { try slot.save(image, key, artwork) } else { failure = error }
                } catch { failure = error.localizedDescription }
                picking = false
            }
        }
    }
    @ViewBuilder private var preview: some View {
        if let video = slot.motion(key, artwork) {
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
