import Foundation

/// Where things sit in Cinematic and Big Picture. Portrait and landscape are saved separately.
/// Offsets are fractions of the screen, measured from the standard place.
struct LiveBoardConsoleLayout: Codable, Equatable {
    var iconScale: Double = 1
    var launchScale: Double = 1
    /// Landscape: position of the Play button, 0...1 across the free space.
    var launchX: Double = 0
    var launchY: Double = 0.72
    /// Portrait: how far the Play button moved from under the title.
    var launchOffsetX: Double = 0
    var launchOffsetY: Double = 0
    var railY: Double = 0
    var titleX: Double = 0
    var titleY: Double = 0
    var titleScale: Double = 1
    var nameX: Double = 0
    var nameY: Double = 0
    var nameScale: Double = 1
    init() {}
    private enum CodingKeys: String, CodingKey { case iconScale, launchScale, launchX, launchY, launchOffsetX, launchOffsetY, railY, titleX, titleY, titleScale, nameX, nameY, nameScale }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys, _ fallback: Double) throws -> Double { try values.decodeIfPresent(Double.self, forKey: key) ?? fallback }
        iconScale = try read(.iconScale, 1)
        launchScale = try read(.launchScale, 1)
        launchX = try read(.launchX, 0)
        launchY = try read(.launchY, 0.72)
        launchOffsetX = try read(.launchOffsetX, 0)
        launchOffsetY = try read(.launchOffsetY, 0)
        railY = try read(.railY, 0)
        titleX = try read(.titleX, 0)
        titleY = try read(.titleY, 0)
        titleScale = try read(.titleScale, 1)
        nameX = try read(.nameX, 0)
        nameY = try read(.nameY, 0)
        nameScale = try read(.nameScale, 1)
        clamp()
    }
    mutating func clamp() {
        func limit(_ value: Double, _ low: Double, _ high: Double, _ fallback: Double) -> Double { value.isFinite ? min(high, max(low, value)) : fallback }
        iconScale = limit(iconScale, 0.65, 2.5, 1)
        launchScale = limit(launchScale, 0.75, 2, 1)
        launchX = limit(launchX, 0, 1, 0)
        launchY = limit(launchY, 0, 1, 0.72)
        launchOffsetX = limit(launchOffsetX, -1, 1, 0)
        launchOffsetY = limit(launchOffsetY, -1, 1, 0)
        railY = limit(railY, -1, 1, 0)
        titleX = limit(titleX, -1, 1, 0)
        titleY = limit(titleY, -1, 1, 0)
        titleScale = limit(titleScale, 0.6, 2.5, 1)
        nameX = limit(nameX, -1, 1, 0)
        nameY = limit(nameY, -1, 1, 0)
        nameScale = limit(nameScale, 0.6, 4, 1)
    }
    /// The saved entry for an interface and orientation.
    static func key(_ mode: String, landscape: Bool) -> String { landscape ? mode : mode + ":portrait" }
    static func decode(_ value: String, mode: String) -> Self {
        let all = (try? JSONDecoder().decode([String: Self].self, from: Data(value.utf8))) ?? [:]
        if var layout = all[mode] { layout.clamp(); return layout }
        var layout = Self()
        // Portrait starts with the sizes already chosen before it had a layout of its own.
        if mode.hasSuffix(":portrait"), let landscape = all[String(mode.dropLast(":portrait".count))] {
            layout.iconScale = landscape.iconScale; layout.launchScale = landscape.launchScale; layout.clamp()
        }
        return layout
    }
    static func save(_ layout: Self, mode: String, in value: String) -> String {
        var all = (try? JSONDecoder().decode([String: Self].self, from: Data(value.utf8))) ?? [:]
        var layout = layout; layout.clamp(); all[mode] = layout
        return String(data: (try? JSONEncoder().encode(all)) ?? Data(), encoding: .utf8) ?? "{}"
    }
}
