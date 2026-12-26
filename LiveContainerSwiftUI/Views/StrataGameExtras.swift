import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import WebKit
import AVFoundation

/// Opens Game Design for a game.
struct StrataGameSheet: Identifiable {
    let app: LCAppModel
    var id: String { liveBoardAppKey(app) }
}

struct StrataGameSheetView: View {
    let sheet: StrataGameSheet
    let artwork: LiveBoardArtworkStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            StrataGameDesign(app: sheet.app, artwork: artwork)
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

struct StrataCommunityView: View {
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

struct StrataPreviewSoundView: View {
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

/// Searches the web for a game's pictures, GIFs and videos, and saves the chosen one as its artwork.
struct StrataArtworkBrowser: View {
    let app: LCAppModel
    let slot: StrataArtSlot
    let artwork: LiveBoardArtworkStore
    @StateObject private var page = StrataPicturePage()
    @State private var query = ""
    @State private var showingPage = false
    @State private var chosen: StrataPicturePage.Found?
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $query).submitLabel(.search).onSubmit(search)
                Menu {
                    ForEach(StrataPicturePage.Engine.allCases, id: \.self) { engine in
                        Button { page.engine = engine; search() } label: {
                            if page.engine == engine { Label(engine.rawValue, systemImage: "checkmark") } else { Text(engine.rawValue) }
                        }
                    }
                } label: { Text(page.engine.rawValue).font(.subheadline) }
            }
            .padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14)).padding(.top, 8)
            Picker("Kind", selection: $page.media) { ForEach(StrataPicturePage.Media.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Picker("View", selection: $showingPage) { Text(page.found.isEmpty ? "Results" : "Results (\(page.found.count))").tag(false); Text("Web page").tag(true) }.pickerStyle(.segmented)
            if page.media == .videos, showingPage {
                Text("Open a result and tap the site’s own Download button. Strata catches the file. Videos up to 100 MB; MP4 or MOV.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let progress = page.downloading { HStack(spacing: 8) { ProgressView(); Text("Downloading \(progress)…").font(.caption).lineLimit(1) } }
            if let problem = page.problem { Text(problem).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center) }
            ZStack {
                // Stays alive behind the results: it is where they come from.
                StrataPictureWebView(web: page.web).opacity(showingPage ? 1 : 0).allowsHitTesting(showingPage)
                if !showingPage { grid }
            }.padding(.horizontal, -16)
        }
        .padding(.horizontal, 16)
        .navigationTitle("Find online")
        .onAppear {
            guard query.isEmpty else { return }
            query = suggestion
            search()
        }
        .onChange(of: page.media) { media in
            query = suggestion
            // Video files are only on the pages themselves, so start there.
            showingPage = media == .videos
            search()
        }
        .onChange(of: showingPage) { if !$0 { page.collect() } }
        .onChange(of: page.caught) { file in if let file { page.caught = nil; chosen = file } }
        .sheet(item: $chosen) { found in StrataPictureUse(app: app, slot: slot, picture: found, referer: page.web.url, artwork: artwork) }
    }
    private func search() { page.search(query) }
    private var suggestion: String {
        let name = LiveBoardAppCustomization.shared.name(app)
        switch page.media {
        case .pictures: return name + " " + slot.searchWords
        case .gifs: return name + " game gif"
        case .videos: return name + " live wallpaper mp4 download"
        }
    }
    private var emptyText: String {
        page.media == .videos ? "Video files appear here after you open a page that has them. Use Web page to browse." : "Try another search, or open Web page, browse to a picture and come back."
    }
    private var grid: some View {
        ScrollView {
            if page.found.isEmpty {
                VStack(spacing: 12) {
                    if page.loading { ProgressView(); Text("Searching…") }
                    else if let failure = page.failure { Text(failure) }
                    else { Text("Nothing found here yet."); Text(emptyText).font(.footnote) }
                }.multilineTextAlignment(.center).foregroundStyle(.secondary).padding(40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(page.found) { item in
                    Button { chosen = item } label: { tile(item) }.buttonStyle(.strataPlain)
                }
            }.padding(.horizontal, 16)
            Text("These belong to their owners. The one you choose is saved only on this iPhone.").font(.caption).foregroundStyle(.secondary).padding(16)
        }
    }
    private func tile(_ item: StrataPicturePage.Found) -> some View {
        Color.white.opacity(0.06).aspectRatio(16 / 10, contentMode: .fit)
            .overlay {
                if let thumbnail = item.thumbnail { AsyncImage(url: thumbnail) { $0.resizable().scaledToFill() } placeholder: { ProgressView() } }
                else { Image(systemName: "film").font(.title) }
            }
            .overlay(alignment: .bottomLeading) {
                if let badge = item.badge {
                    Text(badge).font(.system(size: 10, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.65), in: Capsule()).padding(7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}

@MainActor private final class StrataPicturePage: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    struct Found: Identifiable, Hashable { let id: String; let full: URL; let thumbnail: URL?; let badge: String? }
    enum Media: String, CaseIterable { case pictures = "Pictures", gifs = "GIFs", videos = "Videos" }
    enum Engine: String, CaseIterable {
        case bing = "Bing", google = "Google", duck = "DuckDuckGo"
        func url(_ query: String, _ media: Media) -> URL? {
            var parts: URLComponents?
            switch self {
            case .bing: parts = URLComponents(string: media == .videos ? "https://www.bing.com/search" : "https://www.bing.com/images/search")
            case .google: parts = URLComponents(string: "https://www.google.com/search")
            case .duck: parts = URLComponents(string: "https://duckduckgo.com/")
            }
            var items = [URLQueryItem(name: "q", value: query)]
            // Videos use an ordinary web search: it leads to pages with real files instead of players.
            if media != .videos {
                if self == .google { items.append(URLQueryItem(name: "tbm", value: "isch")) }
                if self == .duck { items += [URLQueryItem(name: "iax", value: "images"), URLQueryItem(name: "ia", value: "images")] }
            }
            if media == .gifs {
                switch self {
                case .bing: items.append(URLQueryItem(name: "qft", value: " filterui:photo-animatedgif"))
                case .google: items.append(URLQueryItem(name: "tbs", value: "itp:animated"))
                case .duck: items.append(URLQueryItem(name: "iaf", value: "type:gif"))
                }
            }
            parts?.queryItems = items
            return parts?.url
        }
    }
    @Published var engine = Engine.bing
    @Published var media = Media.pictures
    @Published private(set) var found: [Found] = []
    @Published private(set) var loading = false
    @Published private(set) var failure: String?
    @Published private(set) var downloading: String?
    @Published private(set) var problem: String?
    /// A file the user downloaded on a page.
    @Published var caught: Found?
    private var target: URL?
    let web: WKWebView
    override init() {
        let configuration = WKWebViewConfiguration()
        // Desktop result pages list the full-size address of every picture.
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.allowsInlineMediaPlayback = true
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 1400), configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
    }
    func search(_ query: String) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty, let url = engine.url(query, media) else { return }
        found = []; failure = nil; problem = nil; loading = true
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
        let error = error as NSError
        loading = false
        // A page that turned into a download, or was replaced by another, hasn't failed.
        guard error.code != NSURLErrorCancelled, !(error.domain == "WebKitErrorDomain" && error.code == 102) else { return }
        failure = error.localizedDescription
    }

    // MARK: Catching downloads
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let type = navigationResponse.response.mimeType?.lowercased() ?? ""
        let file = navigationResponse.isForMainFrame && (type.hasPrefix("video/") || type == "image/gif" || !navigationResponse.canShowMIMEType)
        decisionHandler(file ? .download : .allow)
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
    /// Links that ask for a new window open here instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping @MainActor (URL?) -> Void) {
        loading = false
        var ext = (suggestedFilename as NSString).pathExtension.lowercased()
        let type = response.mimeType?.lowercased() ?? ""
        if type == "video/mp4" { ext = "mp4" } else if type == "video/quicktime" { ext = "mov" } else if type == "image/gif" { ext = "gif" }
        guard LiveBoardArtworkFiles.motionExtensions.contains(ext) || ["jpg", "jpeg", "png", "webp", "heic"].contains(ext) else {
            problem = "“\(suggestedFilename)” isn’t a picture, GIF, MP4 or MOV file."; completionHandler(nil); return
        }
        guard response.expectedContentLength <= 100 * 1024 * 1024 else { problem = "That file is larger than 100 MB. Try a smaller size."; completionHandler(nil); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        target = url; downloading = suggestedFilename; problem = nil
        completionHandler(url)
    }
    func downloadDidFinish(_ download: WKDownload) {
        downloading = nil
        if let target { caught = Found(id: target.path, full: target, thumbnail: nil, badge: nil) }
        target = nil
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if downloading != nil { problem = "The download stopped: \(error.localizedDescription)" }
        downloading = nil; target = nil
    }

    // MARK: Reading results
    func collect() {
        web.evaluateJavaScript(Self.script) { [weak self] value, _ in
            guard let self, let text = value as? String,
                  let list = try? JSONDecoder().decode([[String]].self, from: Data(text.utf8)) else { return }
            let gifs = self.media == .gifs
            var next = list.compactMap { item -> Found? in
                guard item.count == 3, let full = URL(string: item[0]) else { return nil }
                let video = item[2] == "video"
                let gif = gifs || full.pathExtension.lowercased() == "gif"
                return Found(id: item[0], full: full, thumbnail: URL(string: item[1]), badge: video ? "VIDEO" : gif ? "GIF" : nil)
            }
            // While looking for videos, a page's ordinary pictures are only noise.
            if self.media == .videos { next = next.filter { $0.badge == "VIDEO" } }
            if !next.isEmpty { self.loading = false }
            if next != self.found { self.found = next }
        }
    }
    private static let script = """
    (function () {
      var out = [], seen = {};
      function add(full, thumb, kind) { if (full && !seen[full]) { seen[full] = 1; out.push([full, thumb || '', kind]); } }
      document.querySelectorAll('video').forEach(function (v) {
        var list = [v.currentSrc, v.src];
        v.querySelectorAll('source').forEach(function (s) { list.push(s.src); });
        list.forEach(function (u) { if (u && u.indexOf('http') === 0 && !/\\.(webm|m3u8)(\\?|$)/i.test(u)) add(u, v.poster, 'video'); });
      });
      document.querySelectorAll('a[href]').forEach(function (a) { if (/^http.*\\.(mp4|mov|m4v)(\\?|$)/i.test(a.href)) add(a.href, '', 'video'); });
      document.querySelectorAll('a.iusc[m]').forEach(function (a) {
        try { var m = JSON.parse(a.getAttribute('m')); add(m.murl, m.turl, 'image'); } catch (e) {}
      });
      if (out.length < 4) {
        document.querySelectorAll('img').forEach(function (i) {
          var u = i.currentSrc || i.src || '';
          if (u.indexOf('http') !== 0 && u.indexOf('data:image/') !== 0) return;
          if (Math.max(i.naturalWidth, i.clientWidth) < 140 || Math.max(i.naturalHeight, i.clientHeight) < 90) return;
          add(u, u, 'image');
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
    let slot: StrataArtSlot
    let picture: StrataPicturePage.Found
    let referer: URL?
    let artwork: LiveBoardArtworkStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    /// A GIF or video file, kept as it is so it stays animated.
    @State private var motion: URL?
    @State private var note: String?
    var body: some View {
        NavigationView {
            Form {
                Section {
                    if let motion {
                        StrataMotionView(url: motion, playing: true, maxPixels: 640).frame(maxWidth: .infinity).frame(height: 220).listRowInsets(EdgeInsets())
                        Label(motion.pathExtension.lowercased() == "gif" ? "Animated GIF" : "Video, plays without sound", systemImage: "play.circle").font(.footnote).foregroundStyle(.secondary)
                    } else if let image {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity).frame(maxHeight: 260)
                        Text("\(Int(image.size.width * image.scale)) × \(Int(image.size.height * image.scale))").font(.footnote).foregroundStyle(.secondary)
                    } else if note == nil { HStack { ProgressView(); Text("Downloading…") } }
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                }
                if image != nil || motion != nil {
                    Section { Button { use(slot) } label: { Label("Use as \(slot.title.lowercased())", systemImage: "checkmark.circle.fill").font(.headline) } }
                    Section("Or use it as") {
                        ForEach(StrataArtSlot.allCases.filter { $0 != slot }) { other in Button(other.title) { use(other) } }
                    }
                }
            }
            .navigationTitle("Use this").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .navigationViewStyle(.stack)
        .strataControllerPanel()
        .task { await load() }
        .onDisappear { if let motion { try? FileManager.default.removeItem(at: motion) } }
    }
    private func load() async {
        guard image == nil, motion == nil else { return }
        if await open(picture.full, followsPage: true) { return }
        if let thumbnail = picture.thumbnail, await open(thumbnail) { note = "The original isn’t available, so this is the smaller still version."; return }
        note = "This one couldn’t be downloaded. Check that the link opens a picture, GIF or MP4, or try another."
    }
    private func open(_ url: URL, followsPage: Bool = false) async -> Bool {
        guard let file = await fetch(url) else { return false }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= 100 * 1024 * 1024 else { try? FileManager.default.removeItem(at: file); return false }
        // The first bytes tell what it really is; addresses often don't.
        let head = (try? FileHandle(forReadingFrom: file))?.readData(ofLength: 12) ?? Data()
        let gif = head.starts(with: Data("GIF8".utf8)), video = head.count >= 8 && head.dropFirst(4).starts(with: Data("ftyp".utf8)) && !["heic", "avif", "mif1"].contains(String(decoding: head.dropFirst(8), as: UTF8.self))
        if gif || video {
            let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(gif ? "gif" : "mp4")
            guard (try? FileManager.default.moveItem(at: file, to: kept)) != nil else { return false }
            if video {
                let playable = (try? await AVURLAsset(url: kept).load(.isPlayable)) ?? false
                guard playable else { try? FileManager.default.removeItem(at: kept); return false }
            }
            motion = kept
            return true
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            // Not a picture: perhaps a web page, which usually names its main video or picture.
            guard followsPage, size < 4_000_000, let data = try? Data(contentsOf: file) else { return false }
            for link in Self.mainMedia(String(decoding: data, as: UTF8.self), page: url) { if await open(link) { return true } }
            return false
        }
        image = UIImage(cgImage: decoded)
        return true
    }
    private static func mainMedia(_ page: String, page address: URL) -> [URL] {
        var found: [URL] = []
        for name in ["og:video:secure_url", "og:video:url", "og:video", "og:image:secure_url", "og:image", "twitter:image"] {
            let quoted = NSRegularExpression.escapedPattern(for: name)
            for pattern in ["<meta[^>]*[\"']\(quoted)[\"'][^>]*content=[\"']([^\"']+)", "<meta[^>]*content=[\"']([^\"']+)[\"'][^>]*[\"']\(quoted)[\"']"] {
                guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                      let match = expression.firstMatch(in: page, range: NSRange(page.startIndex..., in: page)),
                      let range = Range(match.range(at: 1), in: page),
                      let url = URL(string: page[range].replacingOccurrences(of: "&amp;", with: "&"), relativeTo: address)?.absoluteURL else { continue }
                if ["http", "https"].contains(url.scheme ?? ""), !found.contains(url) { found.append(url) }
            }
        }
        return found
    }
    private func fetch(_ url: URL) async -> URL? {
        if url.isFileURL { return url }
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        if url.scheme == "data" {
            guard let data = try? Data(contentsOf: url), (try? data.write(to: kept)) != nil else { return nil }
            return kept
        }
        var request = URLRequest(url: url, timeoutInterval: 40)
        // Many sites only send pictures to a page that shows them.
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        guard let (file, _) = try? await URLSession.shared.download(for: request), (try? FileManager.default.moveItem(at: file, to: kept)) != nil else { return nil }
        return kept
    }
    private func use(_ slot: StrataArtSlot) {
        do {
            if let motion { try slot.saveMotion(motion, app, artwork) }
            else if let image { try slot.save(image, app, artwork) }
            note = "Saved as \(slot.title.lowercased()). Tap Done to go back."
        } catch { note = error.localizedDescription }
    }
}

/// Uses a picture, GIF or video straight from a copied link, or a copied picture.
struct StrataLinkBar: View {
    let app: LCAppModel
    /// Where it goes; nil asks after showing it.
    let slot: StrataArtSlot?
    let artwork: LiveBoardArtworkStore
    @State private var address = ""
    @State private var chosen: StrataPicturePage.Found?
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "link").foregroundStyle(.secondary)
                TextField("Paste a picture, GIF or video link", text: $address)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true).submitLabel(.go).onSubmit(open)
                Button(action: paste) { pill("Paste", filled: address.isEmpty) }.buttonStyle(.strataPlain).accessibilityIdentifier("design.paste")
                if !address.isEmpty { Button(action: open) { pill("Use", filled: true) }.buttonStyle(.strataPlain).accessibilityIdentifier("design.useLink") }
            }
            .padding(.leading, 14).padding(.trailing, 8).frame(minHeight: 52)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            else if slot == nil { Text("You’ll see it first, then choose background, cover or icon.").font(.caption).foregroundStyle(.secondary) }
        }
        .sheet(item: $chosen, onDismiss: { address = "" }) { StrataPictureUse(app: app, slot: slot ?? .background, picture: $0, referer: nil, artwork: artwork) }
    }
    private func pill(_ title: String, filled: Bool) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 36)
            .foregroundStyle(filled ? Color.black : .white).background(filled ? Color.white : .white.opacity(0.15), in: Capsule()).contentShape(Capsule())
    }
    /// A copied link opens right away; a copied picture works too.
    private func paste() {
        problem = nil
        let board = UIPasteboard.general
        if let text = (board.url?.absoluteString ?? board.string)?.trimmingCharacters(in: .whitespacesAndNewlines), StrataGameLink.url(text) != nil { address = text; open(); return }
        if let data = board.image?.pngData() {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            if (try? data.write(to: file)) != nil { chosen = StrataPicturePage.Found(id: file.path, full: file, thumbnail: nil, badge: nil); return }
        }
        problem = "Copy a link or a picture first, then tap Paste."
    }
    private func open() {
        guard let url = StrataGameLink.url(address), url.scheme != "discord" else { problem = "That doesn’t look like a link."; return }
        problem = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        chosen = StrataPicturePage.Found(id: url.absoluteString, full: url, thumbnail: nil, badge: nil)
    }
}
