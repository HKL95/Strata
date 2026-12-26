import SwiftUI

enum LiveBoardMode: String, CaseIterable, Identifiable {
    case ios, cinematic, bigPicture, switchboard, shelf, arcade
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ios: return "iOS Home"
        case .cinematic: return "Cinematic"
        case .bigPicture: return "Big Picture"
        case .switchboard: return "Switchboard"
        case .shelf: return "Shelf"
        case .arcade: return "Arcade"
        }
    }
    var symbol: String {
        switch self {
        case .ios: return "square.grid.3x3.fill"
        case .cinematic: return "rectangle.stack.fill"
        case .bigPicture: return "gamecontroller.fill"
        case .switchboard: return "rectangle.split.3x1.fill"
        case .shelf: return "square.grid.3x2.fill"
        case .arcade: return "app.badge.fill"
        }
    }
    var detail: String {
        switch self {
        case .ios: return "A familiar, compact app grid."
        case .cinematic: return "A cinematic carousel with controller navigation."
        case .bigPicture: return "A cover library with controller navigation."
        case .switchboard: return "A clean horizontal game row with controller navigation."
        case .shelf: return "A full-screen poster grid tinted by the selected game."
        case .arcade: return "A full-screen grid of rounded app tiles tinted by the selected game."
        }
    }
}

// The existing list stays mounted to retain install, deep-link and JIT delegates.
struct LiveBoardRootView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage("LiveBoardMode", store: LCUtils.appGroupUserDefault) private var mode = "ios"
    @State private var interfacePresented = false
    @State private var settingsPresented = false
    @AppStorage("StrataResumeAfterSystemClose", store: LCUtils.appGroupUserDefault) private var resumeAfterSystemClose = false
    @AppStorage("StrataKeepGuestAlive", store: LCUtils.appGroupUserDefault) private var keepGuestAlive = false
    @State private var destinationPresented = false
    @AppStorage("StrataHiddenInterfaces", store: LCUtils.appGroupUserDefault) private var hiddenModes = ""
    @State private var editingModes = false
    @AppStorage(StrataInterfaceSplit.key, store: LCUtils.appGroupUserDefault) private var split = false

    private var hidden: Set<String> { Set(hiddenModes.split(separator: ",").map(String.init)) }
    private var listedModes: [LiveBoardMode] {
        if editingModes { return LiveBoardMode.allCases }
        return LiveBoardMode.allCases.filter { mode == $0.rawValue || !hidden.contains($0.rawValue) }
    }
    private func mark(_ option: LiveBoardMode) -> String {
        if mode == option.rawValue { return "checkmark.circle.fill" }
        if !editingModes { return "circle" }
        return hidden.contains(option.rawValue) ? "eye.slash" : "eye"
    }
    private func toggleHidden(_ id: String) {
        var next = hidden
        if next.remove(id) == nil { next.insert(id) }
        hiddenModes = next.sorted().joined(separator: ",")
    }

    var body: some View {
        LCAppListView(openInterface: { interfacePresented = true })
        .onAppear { if mode == "dashboard" || mode == "spotlight" { mode = "cinematic" }; StrataMemoryOverlay.shared.apply() }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $interfacePresented, onDismiss: { editingModes = false; NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil) }) {
            NavigationView {
                ScrollView {
                    VStack(spacing: 16) {
                        Button { interfacePresented = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { settingsPresented = true } } label: {
                            Label("Settings", systemImage: "gearshape.fill").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(20)
                                .background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 24))
                        }.buttonStyle(.strataPlain).accessibilityIdentifier("interface.settings")
                        VStack(spacing: 14) { StrataInterfaceSplitSettings() }
                            .padding(20).background(Color.white.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 24))
                        if !split { ForEach(listedModes) { option in
                            Button {
                                if !editingModes { mode = option.rawValue }
                                else if mode != option.rawValue { toggleHidden(option.rawValue) }
                            } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: option.symbol).font(.title).frame(width: 48)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(option.title).font(.headline)
                                        Text(option.detail).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: mark(option))
                                        .foregroundStyle(.blue)
                                }.padding(20)
                                    .background(Color.white.opacity(mode == option.rawValue ? 0.12 : 0.05))
                                    .clipShape(RoundedRectangle(cornerRadius: 24))
                            }.buttonStyle(.strataPlain)
                                .accessibilityAddTraits(mode == option.rawValue ? .isSelected : [])
                        } }
                        if !split { Button(editingModes ? "Finish hiding" : "Hide interfaces…") { editingModes.toggle() }
                            .accessibilityIdentifier("interface.hide") }
                        if editingModes { Text("Tap an interface to hide or show it. The one in use can’t be hidden.").font(.caption).foregroundStyle(.secondary) }
                        Toggle("Reopen the running app if iOS closes Strata in the background", isOn: $resumeAfterSystemClose).padding(.horizontal, 20).padding(.vertical, 8)
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("Keep the running app alive in the background", isOn: $keepGuestAlive)
                            Text("Lets you switch to another app and come back without losing progress. Uses more battery; iOS may still close very large games when memory runs out.").font(.caption).foregroundStyle(.secondary)
                        }.padding(.horizontal, 20).padding(.vertical, 8)
                        StrataPageLink { StrataPhoneAppsView() } label: { Label("iPhone Apps", systemImage: "iphone.and.arrow.forward").padding() }
                        StrataCreditsButton(location: "interface.about").padding(18).liveBoardGlass(radius: 20)
                    }.padding()
                }
                .navigationTitle("Interface")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { interfacePresented = false } } }
            }.navigationViewStyle(.stack).strataControllerPanel()
        }
        .sheet(isPresented: $destinationPresented, onDismiss: { sharedModel.selectedTab = .apps; NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil) }) {
            VStack(spacing: 0) {
                HStack { Spacer(); Button("Done") { destinationPresented = false }.padding() }
                switch sharedModel.selectedTab {
                case .sources: LCSourcesView()
                case .tweaks: LCTweaksView()
                case .settings: LCSettingsView()
                case .apps: EmptyView()
                }
            }.strataControllerPanel(dismiss: { destinationPresented = false })
        }
        .onReceive(NotificationCenter.default.publisher(for: .strataOpenSettings)) { _ in
            NotificationCenter.default.post(name: LiveBoardControllerInput.pauseNotification, object: nil)
            if interfacePresented { interfacePresented = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { settingsPresented = true } } else { settingsPresented = true }
        }
        .fullScreenCover(isPresented: $settingsPresented, onDismiss: { NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil) }) {
            StrataSettingsApp(openInterface: { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { interfacePresented = true } }, close: { settingsPresented = false })
                .environmentObject(sharedModel)
                .strataControllerPanel(dismiss: { settingsPresented = false })
        }
        .onChange(of: sharedModel.selectedTab) { tab in
            if tab != .apps { NotificationCenter.default.post(name: LiveBoardControllerInput.pauseNotification, object: nil) }
            if tab == .apps {
                destinationPresented = false
            } else {
                destinationPresented = true
            }
        }
    }

}
