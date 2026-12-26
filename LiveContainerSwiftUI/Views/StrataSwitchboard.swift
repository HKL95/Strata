import SwiftUI

struct StrataSwitchboard: View {
    let apps: [LCAppModel]
    let launch: (LCAppModel) -> Void
    let manage: (LCAppModel) -> Void
    let openInterface: () -> Void
    let openManagement: () -> Void
    var launchMultitask: ((LCAppModel) -> Void)? = nil
    var launchWithMetalHUD: ((LCAppModel) -> Void)? = nil
    @StateObject private var controller = LiveBoardControllerInput()
    @StateObject private var artwork = LiveBoardArtworkStore()
    @ObservedObject private var customization = LiveBoardAppCustomization.shared
    @AppStorage("LiveBoardModeLibraries", store: LCUtils.appGroupUserDefault) private var savedLibrary = "{}"
    @State private var selectedKey = ""
    @State private var lastGradient: [Color] = [Color(white: 0.17), Color(white: 0.11)]
    @State private var category: String?
    @State private var editingLibrary = false
    @State private var jitSetup = false
    @State private var addingGame = false
    @State private var customizing = false
    @State private var menuPanel = false
    @State private var gamePanel = false
    @AppStorage("LiveBoardFavorites", store: LCUtils.appGroupUserDefault) private var favorites = "[]"
    @State private var gameSheet: StrataGameSheet?
    @ObservedObject private var display = StrataExternalDisplay.shared
    @ObservedObject private var looks = StrataLooks.shared
    @AppStorage(StrataHomeName.key, store: LCUtils.appGroupUserDefault) private var savedHomeName = ""
    @State private var newCategory = ""
    @State private var visible = false
    @State private var busy = false
    @Environment(\.scenePhase) private var phase
    private var libraries: [String: LiveBoardModeLibrary] { LiveBoardLibraryCache.decode(savedLibrary) }
    @AppStorage(LiveBoardSharedCategories.enabledKey, store: LCUtils.appGroupUserDefault) private var universalCategories = true
    @AppStorage("LiveBoardConsoleSounds", store: LCUtils.appGroupUserDefault) private var sounds = true
    @StateObject private var audio = LiveBoardNavigationAudio()
    private var library: LiveBoardModeLibrary { _ = universalCategories; return LiveBoardSharedCategories.library(libraries, mode: "switchboard") }
    private var filtered: [LCAppModel] { let state = library; return apps.filter { !state.hidden.contains(liveBoardAppKey($0)) && (category == nil || state.assignments[liveBoardAppKey($0)] == category) } }
    private var selected: LCAppModel? { filtered.first { liveBoardAppKey($0) == selectedKey } ?? filtered.first }
    private func update(_ change: (inout LiveBoardModeLibrary) -> Void) {
        var all = libraries; var state = library; change(&state); LiveBoardSharedCategories.store(state, mode: "switchboard", into: &all)
        if let data = try? JSONEncoder().encode(all), let value = String(data: data, encoding: .utf8) { savedLibrary = value }
    }
    var body: some View {
        GeometryReader { geo in
            // Console-style home: one edge-to-edge row of large square tiles. The row scrolls only as far as
            // needed to keep the selection visible, so tiles run off the screen edge instead of being clipped
            // inside an inset page.
            let margin = max(28, geo.safeAreaInsets.leading + 20)
            let tile = max(96, min(geo.size.height * 0.46, geo.size.width * 0.62, 300))
            let items = filtered
            let state = library
            ZStack {
                // Tinted by the selected game's artwork or icon.
                LinearGradient(colors: (selected.flatMap { StrataGameColors.gradient(artwork, app: $0) }) ?? lastGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.35), value: ((selected.flatMap { StrataGameColors.gradient(artwork, app: $0) }) ?? lastGradient).description)
                    .onChange(of: selected.flatMap { StrataGameColors.gradient(artwork, app: $0) }?.description) { _ in if let next = selected.flatMap({ StrataGameColors.gradient(artwork, app: $0) }) { lastGradient = next } }
                liveBackdrop
                VStack(alignment: .leading, spacing: 0) {
                    statusBar.strataOccupied().padding(.horizontal, margin).padding(.top, 10)
                    categoryStrip.strataOccupied().padding(.horizontal, margin).padding(.top, 4)
                    Spacer(minLength: 4)
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .bottom, spacing: tile * 0.07) {
                                ForEach(items, id: \.self) { app in gameTile(app, size: tile, visible: items, state: state) }
                            }
                            .padding(.horizontal, margin)
                            .padding(.vertical, 8)
                        }
                        .frame(height: tile + 64).strataOccupied()
                        .ignoresSafeArea(.container, edges: .horizontal)
                        .accessibilityIdentifier("switchboard.row")
                        .onChange(of: selectedKey) { key in
                            StrataLastSelection.key = key
                            if sounds && audible { audio.play() }
                            withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(key, anchor: UnitPoint(x: 0.22, y: 0.5)) }
                        }
                    }
                    if filtered.isEmpty { Text("No apps here. Add apps or change this category.").foregroundStyle(.secondary).padding(.horizontal, margin) }
                    Spacer(minLength: 4)
                    shortcutButtons.strataOccupied().frame(maxWidth: .infinity)
                    Spacer(minLength: 4)
                    Divider().overlay(Color.white.opacity(0.12))
                    HStack {
                        Image(systemName: "gamecontroller.fill").foregroundStyle(.secondary)
                        Spacer()
                        if controller.connected {
                            HStack(spacing: 18) { Label("Options", systemImage: controller.detailsSymbol); Label("Open", systemImage: controller.confirmSymbol) }
                        }
                    }.font(.subheadline).padding(.horizontal, margin).padding(.vertical, 10).strataOccupied()
                }
            }
        }.foregroundStyle(.white)
        .background(StrataRotationLock())
        .onAppear { visible = true; restoreSelection(); bind() }
        .modifier(StrataSwitchboardPanels(customizing: $customizing, menuPanel: $menuPanel, gamePanel: $gamePanel, gameSheet: $gameSheet, app: selected, artwork: artwork, items: menuItems, gameItems: selected.map(gameItems) ?? [], dismissed: bind))
        .strataGamePreview(selectedKey.isEmpty ? nil : selectedKey, active: visible && !busy)
        .onDisappear { visible = false; controller.stop(); audio.stop() }
        .onChange(of: category) { _ in if sounds && audible { audio.play() } }
        .onChange(of: phase) { value in if value == .active { busy = false; bind() } else { controller.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.pauseNotification)) { _ in controller.stop() }
        .onReceive(NotificationCenter.default.publisher(for: LiveBoardControllerInput.resumeNotification)) { _ in busy = false; bind() }
        .onChange(of: filtered.map(liveBoardAppKey)) { keys in if !keys.contains(selectedKey) { selectedKey = keys.first ?? "" } }
        .sheet(isPresented: $editingLibrary, onDismiss: bind) {
            NavigationView {
                Form {
                    Section("Categories") {
                        HStack { TextField("New category", text: $newCategory); Button("Add") { update { _ = $0.addCategory(newCategory) }; newCategory = "" } }
                        ForEach(library.categories, id: \.self) { value in HStack { Text(value); Spacer(); Button("Remove") { update { $0.removeCategory(value) }; if category == value { category = nil } } } }
                    }
                    Section { Toggle("Same categories in every interface", isOn: Binding(get: { universalCategories }, set: { LiveBoardSharedCategories.setEnabled($0); universalCategories = $0 })); Toggle("Navigation sounds", isOn: $sounds) }
                Section("Shown in this interface") {
                    ForEach(apps, id: \.self) { app in
                        let key = liveBoardAppKey(app)
                        Toggle(customization.name(app), isOn: Binding(get: { !library.hidden.contains(key) }, set: { show in update { if show { $0.hidden.remove(key) } else { $0.hidden.insert(key) } } }))
                    }
                }
                }.navigationTitle("Switchboard Library")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { editingLibrary = false } } }
            }.navigationViewStyle(.stack).strataControllerPanel()
        }.onChange(of: editingLibrary) { value in if value { controller.stop() } }
        .sheet(isPresented: $jitSetup, onDismiss: bind) { LiveBoardJITSetup().strataControllerPanel() }
        .sheet(isPresented: $addingGame, onDismiss: bind) { StrataAddGameView().strataControllerPanel() }
    }
    private func gameTile(_ app: LCAppModel, size tile: CGFloat, visible items: [LCAppModel], state: LiveBoardModeLibrary) -> some View {
        let key = liveBoardAppKey(app)
        let isSelected = key == selectedKey
        let radius = tile * 0.035
        return Button {
                                        if selectedKey == key { activate(app) } else { selectedKey = key }
                                    } label: {
                                        VStack(spacing: 8) {
                                            // Name sits above the selected tile only; space is reserved so the row never jumps.
                                            Text(customization.name(app)).font(.system(size: max(15, tile * 0.075), weight: .medium))
                                                .foregroundStyle(Color(red: 0.25, green: 0.85, blue: 1)).lineLimit(1)
                                                .minimumScaleFactor(0.6).frame(width: tile + 10).opacity(isSelected ? 1 : 0)
                                            ZStack {
                                                Color(white: 0.2)
                                                if let cover = artwork.tile(for: key, kind: .cover) {
                                                    Image(uiImage: cover).resizable().scaledToFill()
                                                } else { LiveBoardIconImage(app: app, dark: false).scaledToFit() }
                                            }
                                            .frame(width: tile, height: tile)
                                            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                                            .padding(5)
                                            .overlay(RoundedRectangle(cornerRadius: radius + 5, style: .continuous)
                                                .strokeBorder(Color(red: 0.25, green: 0.85, blue: 1), lineWidth: isSelected ? 4 : 0))
                                            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                                        }.frame(width: tile + 10)
                                    }.buttonStyle(.plain).id(key)
                                    .strataReorderable(key, all: apps)
                                    .accessibilityLabel(customization.name(app))
                                    .accessibilityIdentifier("switchboard.tile." + key)
                                    .contextMenu {
                                        ForEach(gameItems(app)) { item in Button(item.title, systemImage: item.symbol, action: item.action) }
                                        Divider()
                                        if !(app.appInfo is StrataPhoneAppInfo) && !(app.appInfo is BuiltInSideStoreAppInfo) {
                                            if let launchMultitask { Button("Multitask", systemImage: "rectangle.on.rectangle") { controller.stop(); launchMultitask(app) } }
                                            if let launchWithMetalHUD { Button("Launch with Metal HUD", systemImage: "gauge.with.dots.needle.67percent") { controller.stop(); launchWithMetalHUD(app) } }
                                        }
                                        StrataArrangeMenus(app: app, visible: items, all: apps, categories: state.categories, current: state.assignments[key]) { value in update { $0.assignments[key] = value } }
                                    }
    }

    @ViewBuilder private var liveBackdrop: some View {
        let look = looks.backdrop(selected.map(liveBoardAppKey), video: selected.map { artwork.motionURL(for: liveBoardAppKey($0), kind: .background) != nil } ?? false)
        if look.style != .artwork {
            StrataBackdropView(look: look, colors: StrataLooks.colors(look, app: selected, store: artwork), playing: phase == .active && visible && !busy).ignoresSafeArea()
        }
        StrataGamePicture(app: selected, artwork: artwork, look: look, playing: phase == .active && visible && !busy).ignoresSafeArea()
        StrataAmbientName(name: StrataHomeName.decode(savedHomeName), tint: look.style == .artwork ? nil : StrataLooks.tint(StrataLooks.colors(look, app: selected, store: artwork)), playing: phase == .active && visible && !busy).ignoresSafeArea()
    }
    private func gameItems(_ app: LCAppModel) -> [StrataMenuPanel.Item] {
        let key = liveBoardAppKey(app)
        return StrataGameMenu.items(app, favorite: favoriteKeys.contains(key), launch: { activate(app) },
                                    design: { controller.stop(); gameSheet = StrataGameSheet(app: app) }, toggleFavorite: { toggleFavorite(key) },
                                    settings: { controller.stop(); manage(app) })
    }
    private var favoriteKeys: [String] { (try? JSONDecoder().decode([String].self, from: Data(favorites.utf8))) ?? [] }
    private func toggleFavorite(_ key: String) {
        var keys = favoriteKeys
        if keys.contains(key) { keys.removeAll { $0 == key } } else { keys.append(key) }
        if let data = try? JSONEncoder().encode(keys), let text = String(data: data, encoding: .utf8) { favorites = text }
    }
    private var audible: Bool { phase == .active || UIApplication.shared.applicationState == .active }
    private func restoreSelection() {
        let keys = filtered.map(liveBoardAppKey)
        if let last = StrataLastSelection.key, keys.contains(last) { selectedKey = last } else { selectedKey = keys.first ?? "" }
    }
    private var menuItems: [StrataMenuPanel.Item] {
        var items: [StrataMenuPanel.Item] = []
        if display.canSend { items.append(.init(title: "Show on external display", symbol: "tv") { display.showOnExternal() }) }
        items.append(.init(title: "Add game", symbol: "plus.circle") { controller.stop(); addingGame = true })
        items.append(.init(title: "Customize", symbol: "paintbrush") { controller.stop(); customizing = true })
        items.append(.init(title: "Categories & visibility", symbol: "tag") { editingLibrary = true })
        items.append(.init(title: "Manage apps", symbol: "square.grid.2x2") { controller.stop(); openManagement() })
        items.append(.init(title: "Choose Interface", symbol: "square.grid.3x3.fill") { controller.stop(); openInterface() })
        items.append(.init(title: "Settings", symbol: "gearshape") { controller.stop(); NotificationCenter.default.post(name: .strataOpenSettings, object: nil) })
        items.append(.init(title: "JIT setup", symbol: "bolt.fill") { controller.stop(); jitSetup = true })
        return items
    }
    private var statusBar: some View {
        HStack(spacing: 14) {
            Text("STRATA").font(.headline.weight(.semibold)).tracking(1.5)
            Spacer()
            StrataRefreshBadge()
            Text(Date(), style: .time).font(.headline.monospacedDigit())
            Image(systemName: "wifi")
            Image(systemName: UIDevice.current.batteryState == .charging ? "battery.100percent.bolt" : "battery.75percent")
        }.font(.headline)
    }
    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                Button("All") { category = nil }.opacity(category == nil ? 1 : 0.55)
                ForEach(library.visibleCategories(apps), id: \.self) { value in Button(value) { category = value }.opacity(category == value ? 1 : 0.55) }
            }.font(.subheadline.weight(.semibold)).buttonStyle(.plain)
        }
    }
    private var shortcutButtons: some View {
        HStack(spacing: 22) {
            roundButton("square.grid.2x2.fill", label: "Manage apps", tint: .red) { controller.stop(); openManagement() }
            roundButton("paintpalette.fill", label: "Game Design", tint: .blue) { if let app = selected { controller.stop(); gameSheet = StrataGameSheet(app: app) } }
            roundButton("gearshape.fill", label: "App settings", tint: .gray) { if let app = selected { controller.stop(); manage(app) } }
            StrataLayoutMenu(chooseInterface: { controller.stop(); openInterface() }, addGame: { controller.stop(); addingGame = true }, jitSetup: { controller.stop(); jitSetup = true },
                             categories: { editingLibrary = true }, customize: { controller.stop(); customizing = true }) {
                Image(systemName: "rectangle.3.group").font(.system(size: 20, weight: .semibold)).foregroundStyle(.purple)
                    .frame(width: 50, height: 50).background(Circle().fill(Color(white: 0.27)))
            }
        }.buttonStyle(.plain)
    }
    private func roundButton(_ symbol: String, label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 50, height: 50).background(Circle().fill(Color(white: 0.27)))
        }.accessibilityLabel(label)
    }

    private func activate(_ app: LCAppModel) {
        guard !busy else { return }; busy = true; controller.stop(); if sounds { audio.play(.select) }; launch(app)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { busy = false }
    }
    private func bind() {
        guard visible, !editingLibrary, !jitSetup, !addingGame, !customizing, !menuPanel, gameSheet == nil, !gamePanel, !busy else { return }
        controller.onCommand = { command in
            let items = filtered
            let index = items.firstIndex { liveBoardAppKey($0) == selectedKey } ?? 0
            switch command {
            case .left: if index > 0 { selectedKey = liveBoardAppKey(items[index - 1]) }
            case .right: if index + 1 < items.count { selectedKey = liveBoardAppKey(items[index + 1]) }
            case .confirm: if let app = selected { activate(app) }
            case .details: if selected != nil { controller.stop(); gamePanel = true }
            case .back: openInterface()
            case .menu: controller.stop(); menuPanel = true
            default: break
            }
        }; controller.start()
    }
}

/// Kept apart so the compiler doesn't have to check one very long chain of modifiers.
private struct StrataSwitchboardPanels: ViewModifier {
    @Binding var customizing: Bool
    @Binding var menuPanel: Bool
    @Binding var gamePanel: Bool
    @Binding var gameSheet: StrataGameSheet?
    let app: LCAppModel?
    let artwork: LiveBoardArtworkStore
    let items: [StrataMenuPanel.Item]
    let gameItems: [StrataMenuPanel.Item]
    let dismissed: () -> Void
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $customizing, onDismiss: dismissed) { StrataCustomizeView(app: app, artwork: artwork, advanced: { EmptyView() }) }
            .sheet(isPresented: $menuPanel, onDismiss: dismissed) { StrataMenuPanel(items: items) }
            .sheet(isPresented: $gamePanel, onDismiss: dismissed) { StrataMenuPanel(title: app.map { LiveBoardAppCustomization.shared.name($0) } ?? "Game", items: gameItems) }
            .sheet(item: $gameSheet, onDismiss: dismissed) { StrataGameSheetView(sheet: $0, artwork: artwork) }
    }
}
