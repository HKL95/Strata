import Foundation

/// Storage and resumable migration for user-visible artwork, shared by every interface.
struct LiveBoardArtworkFiles {
    let directory: URL
    let legacyDirectory: URL
    private let fm = FileManager.default

    func prepare() throws {
        for mode in ["All Interfaces"] {
            for kind in ["Covers", "Portraits", "Backgrounds"] {
                try fm.createDirectory(at: directory.appendingPathComponent(mode).appendingPathComponent(kind), withIntermediateDirectories: true)
            }
        }
        let help = "Imported artwork is stored here, in All Interfaces: Covers, Portraits and Backgrounds are used by every interface. Folders named after one interface hold artwork from earlier versions, which is still used until you replace it. Artwork Index.json lists the app assignments managed by Strata. Keep filenames and folders unchanged to retain those assignments. Replacing an assigned image with the same filename is picked up when you return to Strata. New files must be assigned through the app's artwork picker."
        try help.write(to: directory.appendingPathComponent("About Artwork.txt"), atomically: true, encoding: .utf8)
    }
    func visibleURL(_ filename: String) -> URL? {
        let pieces = filename.split(separator: "/", omittingEmptySubsequences: false)
        guard !pieces.isEmpty, pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") }) else { return nil }
        return directory.appendingPathComponent(filename)
    }
    func existingURL(_ filename: String) -> URL? {
        if let url = visibleURL(filename), fm.fileExists(atPath: url.path) { return url }
        guard !filename.contains("/"), !filename.contains("\\"), filename != ".", filename != ".." else { return nil }
        let old = legacyDirectory.appendingPathComponent(filename)
        return fm.fileExists(atPath: old.path) ? old : nil
    }
    static func folder(mode: String, kind: String) -> String? {
        guard ["shared", "cinematic", "bigPicture", "switchboard"].contains(mode), ["cover", "portrait", "background"].contains(kind) else { return nil }
        let interface = mode == "shared" ? "All Interfaces" : mode == "cinematic" ? "Cinematic" : mode == "switchboard" ? "Switchboard" : "Big Picture"
        let type = kind == "cover" ? "Covers" : kind == "portrait" ? "Portraits" : "Backgrounds"
        return interface + "/" + type
    }
    static func sharedID(kind: String, key: String) -> String { "shared:" + kind + ":" + key }
    /// Where a picture may be recorded: the shared one, then what earlier versions kept per interface.
    static func ids(kind: String, key: String) -> [String] {
        [sharedID(kind: kind, key: key), "cinematic:" + kind + ":" + key, "bigPicture:" + kind + ":" + key, kind + ":" + key, "switchboard:" + kind + ":" + key]
    }
    static func assigned(_ map: [String: String], kind: String, key: String) -> String? {
        for id in ids(kind: kind, key: key) { if let file = map[id] { return file } }
        return nil
    }
    static let videoExtensions = ["mp4", "mov", "m4v"]
    static let motionExtensions = ["gif"] + videoExtensions
    static func filename(key: String, ext: String = "jpg") -> String {
        let clean = key.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "-" }
        return String(String(clean).prefix(72)) + "-" + UUID().uuidString + "." + ext
    }
    func migrate(_ mappings: [String: String]) throws -> [String: String] {
        try prepare()
        var updated = mappings
        for (id, filename) in mappings {
            // Entries already migrated remain assigned even if the user removes a file in Files.
            guard !filename.contains("/"), let source = existingURL(filename) else { continue }
            let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
            let modern = parts.count == 3 && ["cinematic", "bigPicture", "switchboard"].contains(parts[0])
            guard parts.first != "shared" else { continue }
            let mode = modern ? parts[0] : "bigPicture"
            let kind = modern ? parts[1] : parts.first ?? ""
            let key = modern ? parts[2] : String(id.dropFirst(kind.count + 1))
            guard let folder = Self.folder(mode: mode, kind: kind) else { continue }
            try fm.createDirectory(at: directory.appendingPathComponent(folder), withIntermediateDirectories: true)
            let relative = folder + "/" + Self.filename(key: key)
            guard let target = visibleURL(relative) else { continue }
            // Keep the private original as a recovery copy; commit a mapping only after copy succeeds.
            do { try fm.copyItem(at: source, to: target); updated[id] = relative }
            catch { continue } // A failed entry keeps its existing mapping and private source.
        }
        return updated
    }
}
