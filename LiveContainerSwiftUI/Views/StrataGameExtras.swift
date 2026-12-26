import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import WebKit

/// The per-game pages every interface can open from a game's options.
struct StrataGameSheet: Identifiable {
    enum Page: String, CaseIterable {
        case artwork, community, look, sound
        var title: String {
            switch self {
            case .artwork: return "Find artwork online"
            case .community: return "Discord & forums"
            case .look: return "Background effect"
            case .sound: return "Preview sound"
            }
        }
        var symbol: String {
            switch self {
            case .artwork: return "photo.on.rectangle.angled"
            case .community: return "bubble.left.and.bubble.right.fill"
            case .look: return "drop.fill"
            case .sound: return "music.note"
            }
        }
    }
    let app: LCAppModel
    let page: Page
    var id: String { page.rawValue + liveBoardAppKey(app) }
}

struct StrataGameSheetView: View {
    let sheet: StrataGameSheet
    let artwork: LiveBoardArtworkStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            Group {
                switch sheet.page {
                case .artwork: StrataArtworkBrowser(app: sheet.app, artwork: artwork)
                case .community: StrataCommunityView(app: sheet.app)
                case .look: StrataLookEditor(app: sheet.app, artwork: artwork)
                case .sound: StrataPreviewSoundView(app: sheet.app)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .strataControllerPanel()
    }
}

// MARK: Discord and forum links

struct StrataGameLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var address: String
    /// Accepts a bare address such as discord.gg/abc.
    static func url(_ text: String) -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") { value = "https://" + value }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "discord" { return url }
        guard ["http", "https"].contains(scheme), url.host?.contains(".") == true else { return nil }
        return url
    }
    @MainActor static func all(_ key: String) -> [StrataGameLink] { saved[key] ?? [] }
    @MainActor static func store(_ links: [StrataGameLink], for key: String) {
        var map = saved
        map[key] = links.isEmpty ? nil : links
        if let data = try? JSONEncoder().encode(map) { LCUtils.appGroupUserDefault.set(String(data: data, encoding: .utf8), forKey: "StrataGameLinks") }
    }
    @MainActor private static var saved: [String: [StrataGameLink]] {
        let text = LCUtils.appGroupUserDefault.string(forKey: "StrataGameLinks") ?? "{}"
        return (try? JSONDecoder().decode([String: [StrataGameLink]].self, from: Data(text.utf8))) ?? [:]
    }
}

private struct StrataCommunityView: View {
    let app: LCAppModel
    @State private var links: [StrataGameLink] = []
    @State private var title = ""
    @State private var address = ""
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        Form {
            if !links.isEmpty {
                Section("Tap to open") {
                    ForEach(links) { link in
                        HStack {
                            Button { open(link) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(link.title).foregroundStyle(.primary)
                                    Text(link.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.strataPlain)
                            Button { save(links.filter { $0.id != link.id }) } label: { Image(systemName: "trash").foregroundStyle(.red) }
                                .buttonStyle(.strataPlain).accessibilityLabel("Remove \(link.title)")
                        }
                    }
                }
            }
            Section {
                TextField("Name, e.g. Discord", text: $title)
                TextField("discord.gg/… or a forum address", text: $address)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                Button("Add link") { add() }.disabled(StrataGameLink.url(address) == nil)
            } header: { Text("Add a link") } footer: { Text("Discord invites open in the Discord app if it’s installed.") }
        }
        .navigationTitle("Discord & forums")
        .onAppear { links = StrataGameLink.all(key) }
    }
    private func add() {
        guard let url = StrataGameLink.url(address) else { return }
        let host = url.host ?? ""
        let fallback = host.contains("discord") || url.scheme == "discord" ? "Discord" : host
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        save(links + [StrataGameLink(title: name.isEmpty ? fallback : name, address: address.trimmingCharacters(in: .whitespacesAndNewlines))])
        title = ""; address = ""
    }
    private func save(_ next: [StrataGameLink]) { links = next; StrataGameLink.store(next, for: key) }
    private func open(_ link: StrataGameLink) { if let url = StrataGameLink.url(link.address) { UIApplication.shared.open(url) } }
}

// MARK: Preview sound

private struct StrataPreviewSoundView: View {
    let app: LCAppModel
    @ObservedObject private var sounds = StrataGameSounds.shared
    @AppStorage(StrataGameSounds.enabledKey, store: LCUtils.appGroupUserDefault) private var enabled = true
    @State private var importing = false
    @State private var failure: String?
    private var key: String { liveBoardAppKey(app) }
    var body: some View {
        let current = sounds.url(key)
        Form {
            Section {
                Button(current == nil ? "Choose a sound…" : "Replace sound…") { importing = true }
                if let current {
                    Button("Play") { StrataAudio.shared.playPreview(current) }
                    Button("Stop") { sounds.stop() }
                    Button("Remove sound", role: .destructive) { sounds.stop(); sounds.remove(key) }
                }
            } footer: { Text("Plays when you stop on this game. Pick any audio file from Files, up to 50 MB; long tracks fade out after 30 seconds.") }
            Section { Toggle("Play game previews", isOn: $enabled) }
            if let failure { Text(failure).foregroundStyle(.red) }
        }
        .navigationTitle("Preview sound")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            do {
                try sounds.set(try result.get(), for: key); failure = nil
                if let url = sounds.url(key) { StrataAudio.shared.playPreview(url) }
            } catch { failure = error.localizedDescription }
        }
        .onDisappear { sounds.stop() }
    }
}

// MARK: Artwork search

/// Searches the web for a game's pictures and saves the chosen one as its artwork.
private struct StrataArtworkBrowser: View {
    let app: LCAppModel
    let artwork: LiveBoardArtworkStore
    @StateObject private var page = StrataPicturePage()
    @State private var query = ""
    @State private var showingPage = false
    @State private var chosen: StrataPicturePage.Picture?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search pictures", text: $query).submitLabel(.search).onSubmit { page.search(query) }
                Menu {
                    ForEach(StrataPicturePage.Engine.allCases, id: \.self) { engine in
                        Button { page.engine = engine; page.search(query) } label: {
                            if page.engine == engine { Label(engine.rawValue, systemImage: "checkmark") } else { Text(engine.rawValue) }
                        }
                    }
                } label: { Text(page.engine.rawValue).font(.subheadline) }
            }
            .padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 16).padding(.top, 8)
            Picker("View", selection: $showingPage) { Text("Pictures").tag(false); Text("Web page").tag(true) }
                .pickerStyle(.segmented).padding(16)
            ZStack {
                // Stays alive behind the pictures: it is where they come from.
                StrataPictureWebView(web: page.web).opacity(showingPage ? 1 : 0).allowsHitTesting(showingPage)
                if !showingPage { grid }
            }
        }
        .navigationTitle("Find artwork")
        .onAppear {
            guard query.isEmpty else { return }
            query = LiveBoardAppCustomization.shared.name(app) + " game wallpaper"
            page.search(query)
        }
        .onChange(of: showingPage) { if !$0 { page.collect() } }
        .sheet(item: $chosen) { picture in StrataPictureUse(app: app, picture: picture, referer: page.web.url, artwork: artwork) }
    }
    private var grid: some View {
        ScrollView {
            if page.pictures.isEmpty {
                VStack(spacing: 12) {
                    if page.loading { ProgressView(); Text("Searching…") }
                    else if let failure = page.failure { Text(failure) }
                    else { Text("No pictures found here."); Text("Try another search, or open Web page, browse to a picture and come back.").font(.footnote) }
                }.multilineTextAlignment(.center).foregroundStyle(.secondary).padding(40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(page.pictures) { picture in
                    Button { chosen = picture } label: {
                        Color.white.opacity(0.06).aspectRatio(16 / 10, contentMode: .fit)
                            .overlay { AsyncImage(url: picture.thumbnail) { $0.resizable().scaledToFill() } placeholder: { ProgressView() } }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(Rectangle())
                    }.buttonStyle(.strataPlain)
                }
            }.padding(.horizontal, 16)
            Text("Pictures belong to their owners. The one you choose is saved only on this iPhone.").font(.caption).foregroundStyle(.secondary).padding(16)
        }
    }
}

@MainActor private final class StrataPicturePage: NSObject, ObservableObject, WKNavigationDelegate {
    struct Picture: Identifiable, Hashable { let id: String; let full: URL; let thumbnail: URL }
    enum Engine: String, CaseIterable {
        case bing = "Bing", google = "Google", duck = "DuckDuckGo"
        func url(_ query: String) -> URL? {
            var parts: URLComponents?
            switch self {
            case .bing: parts = URLComponents(string: "https://www.bing.com/images/search")
            case .google: parts = URLComponents(string: "https://www.google.com/search")
            case .duck: parts = URLComponents(string: "https://duckduckgo.com/")
            }
            var items = [URLQueryItem(name: "q", value: query)]
            if self == .google { items.append(URLQueryItem(name: "tbm", value: "isch")) }
            if self == .duck { items += [URLQueryItem(name: "iax", value: "images"), URLQueryItem(name: "ia", value: "images")] }
            parts?.queryItems = items
            return parts?.url
        }
    }
    @Published var engine = Engine.bing
    @Published private(set) var pictures: [Picture] = []
    @Published private(set) var loading = false
    @Published private(set) var failure: String?
    let web: WKWebView
    override init() {
        let configuration = WKWebViewConfiguration()
        // Desktop result pages list the full-size address of every picture.
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 1400), configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = true
    }
    func search(_ query: String) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty, let url = engine.url(query) else { return }
        pictures = []; failure = nil; loading = true
        web.load(URLRequest(url: url))
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true; failure = nil }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        collect()
        // Results often fill in just after the page itself.
        for delay in [1.2, 3.0] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.collect(); if delay > 2 { self?.loading = false } } }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }
    private func fail(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        loading = false; failure = error.localizedDescription
    }
    func collect() {
        web.evaluateJavaScript(Self.script) { [weak self] value, _ in
            guard let self, let text = value as? String,
                  let list = try? JSONDecoder().decode([[String]].self, from: Data(text.utf8)) else { return }
            let found = list.compactMap { pair -> Picture? in
                guard pair.count == 2, let full = URL(string: pair[0]), let thumbnail = URL(string: pair[1]) else { return nil }
                return Picture(id: pair[0], full: full, thumbnail: thumbnail)
            }
            if !found.isEmpty { self.loading = false }
            if found != self.pictures { self.pictures = found }
        }
    }
    private static let script = """
    (function () {
      var out = [], seen = {};
      function add(full, thumb) { if (full && !seen[full]) { seen[full] = 1; out.push([full, thumb || full]); } }
      document.querySelectorAll('a.iusc[m]').forEach(function (a) {
        try { var m = JSON.parse(a.getAttribute('m')); add(m.murl, m.turl); } catch (e) {}
      });
      if (out.length < 4) {
        document.querySelectorAll('img').forEach(function (i) {
          var u = i.currentSrc || i.src || '';
          if (u.indexOf('http') !== 0 && u.indexOf('data:image/') !== 0) return;
          if (Math.max(i.naturalWidth, i.clientWidth) < 140 || Math.max(i.naturalHeight, i.clientHeight) < 90) return;
          add(u, u);
        });
      }
      return JSON.stringify(out.slice(0, 90));
    })()
    """
}
private struct StrataPictureWebView: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct StrataPictureUse: View {
    let app: LCAppModel
    let picture: StrataPicturePage.Picture
    let referer: URL?
    let artwork: LiveBoardArtworkStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var note: String?
    var body: some View {
        NavigationView {
            Form {
                Section {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity).frame(maxHeight: 260)
                        Text("\(Int(image.size.width * image.scale)) × \(Int(image.size.height * image.scale))").font(.footnote).foregroundStyle(.secondary)
                    } else if note == nil { HStack { ProgressView(); Text("Downloading…") } }
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                }
                if let image {
                    Section("Use as") {
                        Button("Background") { use(image, .background, ["cinematic", "bigPicture"]) }
                        Button("Game cover") { use(image, .cover, ["cinematic", "bigPicture", "switchboard"]) }
                        Button("Portrait cover") { use(image, .portrait, ["bigPicture"]) }
                    }
                }
            }
            .navigationTitle("Use picture").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .strataControllerPanel()
        .task { await load() }
    }
    private func load() async {
        if let full = await download(picture.full) { image = full; return }
        if let small = await download(picture.thumbnail) { image = small; note = "The full-size picture isn’t available, so this is the smaller version." }
        else { note = "This picture couldn’t be downloaded. Try another one." }
    }
    private func download(_ url: URL) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 25)
        // Many sites only send pictures to a page that shows them.
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request), data.count < 40 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: picture)
    }
    private func use(_ image: UIImage, _ kind: LiveBoardArtworkStore.Kind, _ modes: [String]) {
        do {
            for mode in modes { try artwork.save(image, for: liveBoardAppKey(app), kind: kind, mode: mode) }
            note = "Saved. You can also use it in another place, or tap Done."
        } catch { note = error.localizedDescription }
    }
}
