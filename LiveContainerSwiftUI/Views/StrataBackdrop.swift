import SwiftUI
import MetalKit

/// How an interface's background looks: the game's own artwork, or a live effect drawn on the GPU.
struct StrataLook: Codable, Equatable {
    enum Style: String, Codable, CaseIterable, Identifiable {
        case artwork, flow, water, silk, glass, aurora, dust
        var id: String { rawValue }
        var title: String {
            switch self {
            case .artwork: return "Game artwork"
            case .flow: return "Liquid gradient"
            case .water: return "Water"
            case .silk: return "Silk"
            case .glass: return "Fluted glass"
            case .aurora: return "Aurora"
            case .dust: return "Stardust"
            }
        }
        var index: Float { Float((Self.allCases.firstIndex(of: self) ?? 1) - 1) }
    }
    enum Palette: String, Codable, CaseIterable, Identifiable {
        case game, midnight, gold, ocean, emerald, rose, violet, sunset, graphite
        var id: String { rawValue }
        var title: String { self == .game ? "Game colours" : rawValue.capitalized }
        /// Deep, middle and highlight colours.
        var colors: [SIMD3<Float>] {
            switch self {
            case .game, .midnight: return [SIMD3(0.02, 0.04, 0.12), SIMD3(0.10, 0.20, 0.52), SIMD3(0.55, 0.75, 1.0)]
            case .gold: return [SIMD3(0.05, 0.035, 0.02), SIMD3(0.36, 0.23, 0.08), SIMD3(1.0, 0.82, 0.48)]
            case .ocean: return [SIMD3(0.0, 0.06, 0.12), SIMD3(0.0, 0.32, 0.46), SIMD3(0.55, 0.95, 1.0)]
            case .emerald: return [SIMD3(0.01, 0.07, 0.06), SIMD3(0.02, 0.34, 0.28), SIMD3(0.55, 1.0, 0.80)]
            case .rose: return [SIMD3(0.08, 0.02, 0.07), SIMD3(0.46, 0.12, 0.30), SIMD3(1.0, 0.68, 0.76)]
            case .violet: return [SIMD3(0.05, 0.02, 0.13), SIMD3(0.30, 0.13, 0.58), SIMD3(0.82, 0.68, 1.0)]
            case .sunset: return [SIMD3(0.12, 0.03, 0.10), SIMD3(0.62, 0.20, 0.18), SIMD3(1.0, 0.76, 0.45)]
            case .graphite: return [SIMD3(0.03, 0.03, 0.035), SIMD3(0.19, 0.20, 0.22), SIMD3(0.88, 0.90, 0.95)]
            }
        }
    }
    enum Motion: String, Codable, CaseIterable, Identifiable {
        case still, calm, lively
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var speed: Double {
            switch self {
            case .still: return 0
            case .calm: return 1
            case .lively: return 2.2
            }
        }
    }
    var style: Style = .artwork
    var palette: Palette = .game
    var motion: Motion = .calm
    /// How strongly the game's artwork shows through a live effect.
    var artwork: Double = 0.35

    init(style: Style = .artwork, palette: Palette = .game) { self.style = style; self.palette = palette }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? values.decode(Style.self, forKey: .style)) ?? .artwork
        palette = (try? values.decode(Palette.self, forKey: .palette)) ?? .game
        motion = (try? values.decode(Motion.self, forKey: .motion)) ?? .calm
        artwork = min(1, max(0, (try? values.decode(Double.self, forKey: .artwork)) ?? 0.35))
    }
}

/// One look for everything, plus any game's own.
@MainActor final class StrataLooks: ObservableObject {
    static let shared = StrataLooks()
    private struct Saved: Codable { var common = StrataLook(); var games: [String: StrataLook] = [:] }
    private static let key = "StrataLooks"
    @Published private var saved = Saved()
    private init() {
        guard let text = LCUtils.appGroupUserDefault.string(forKey: Self.key),
              let value = try? JSONDecoder().decode(Saved.self, from: Data(text.utf8)) else { return }
        saved = value
    }
    var common: StrataLook { saved.common }
    func own(_ key: String) -> StrataLook? { saved.games[key] }
    func look(for key: String?) -> StrataLook { key.flatMap { saved.games[$0] } ?? saved.common }
    /// What to draw behind a game. A video is never mixed with an effect: that looked like ghosting.
    func backdrop(_ key: String?, video: Bool) -> StrataLook {
        var look = look(for: key)
        if video, key.flatMap({ own($0) }).map({ $0.style == .artwork }) ?? true { look.style = .artwork }
        return look
    }
    /// `key` nil changes the common look; `look` nil makes a game follow the common look again.
    func set(_ look: StrataLook?, for key: String?) {
        if let key { saved.games[key] = look } else { saved.common = look ?? StrataLook() }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        LCUtils.appGroupUserDefault.set(String(data: data, encoding: .utf8), forKey: Self.key)
    }
    /// Light versions of an effect's colours, for text that should belong to it.
    static func tint(_ colors: [SIMD3<Float>]?) -> [Color]? {
        guard let colors, colors.count == 3 else { return nil }
        return [colors[2] * 0.35 + 0.65, colors[2] * 0.75 + 0.25].map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
    }
    static func colors(_ look: StrataLook, app: LCAppModel?, store: LiveBoardArtworkStore) -> [SIMD3<Float>]? {
        guard look.palette == .game, let app else { return look.palette.colors }
        // nil while artwork is still decoding: the effect keeps its current colours.
        guard let pair = StrataGameColors.gradient(store, app: app), let first = pair.first else { return nil }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(first).getRed(&r, green: &g, blue: &b, alpha: &a)
        let vivid = SIMD3<Float>(Float(r), Float(g), Float(b))
        let white = SIMD3<Float>(repeating: 1)
        return [vivid * 0.14, vivid * 0.8, vivid * 0.6 + white * 0.4]
    }
}

/// A live effect, sized by its container. Shows a plain gradient until the GPU program is ready.
struct StrataBackdropView: View {
    let look: StrataLook
    let colors: [SIMD3<Float>]?
    var playing = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            LinearGradient(colors: fallback, startPoint: .topLeading, endPoint: .bottomTrailing)
            StrataMetalBackdrop(style: look.style == .artwork ? 0 : look.style.index, colors: colors,
                                speed: look.motion.speed, playing: playing && !reduceMotion && look.motion != .still)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private var fallback: [Color] {
        let list = colors ?? look.palette.colors
        return [list[1], list[0]].map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
    }
}

private struct StrataMetalBackdrop: UIViewRepresentable {
    let style: Float
    let colors: [SIMD3<Float>]?
    let speed: Double
    let playing: Bool

    final class Surface: MTKView {
        /// Soft effects don't need every pixel: drawing fewer keeps the phone cool and the interface smooth.
        override func layoutSubviews() {
            super.layoutSubviews()
            let longest = max(bounds.width, bounds.height)
            guard longest > 0 else { return }
            let factor = min(1.5, 960 / longest)
            let size = CGSize(width: max(1, (bounds.width * factor).rounded()), height: max(1, (bounds.height * factor).rounded()))
            if drawableSize != size { drawableSize = size }
            if isPaused { setNeedsDisplay() }
        }
    }

    func makeCoordinator() -> StrataBackdropRenderer { StrataBackdropRenderer(style: style, colors: colors ?? StrataLook.Palette.midnight.colors) }
    func makeUIView(context: Context) -> Surface {
        let view = Surface(frame: .zero, device: StrataBackdropRenderer.device)
        view.autoResizeDrawable = false
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.preferredFramesPerSecond = 30
        view.isUserInteractionEnabled = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = context.coordinator
        StrataBackdropRenderer.prepare { [weak view] in view?.setNeedsDisplay() }
        return view
    }
    func updateUIView(_ view: Surface, context: Context) {
        let renderer = context.coordinator
        renderer.speed = speed
        renderer.show(style: style, colors: colors, animated: playing)
        view.enableSetNeedsDisplay = !playing
        view.isPaused = !playing
        if !playing { view.setNeedsDisplay() }
    }
    static func dismantleUIView(_ view: Surface, coordinator: StrataBackdropRenderer) { view.isPaused = true; view.delegate = nil }
}

final class StrataBackdropRenderer: NSObject, MTKViewDelegate {
    static let device = MTLCreateSystemDefaultDevice()
    private static let queue = device?.makeCommandQueue()
    private static var pipeline: MTLRenderPipelineState?
    private static var waiting: [() -> Void]? = []
    private static var started = false

    /// Compiles the effect once, away from the main thread.
    static func prepare(_ ready: @escaping () -> Void) {
        if pipeline != nil { ready(); return }
        waiting?.append(ready)
        guard !started, let device else { return }
        started = true
        DispatchQueue.global(qos: .userInitiated).async {
            var result: MTLRenderPipelineState?
            do {
                let library = try device.makeLibrary(source: StrataBackdropShader.source, options: nil)
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "st_vertex")
                descriptor.fragmentFunction = library.makeFunction(name: "st_fragment")
                descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                result = try device.makeRenderPipelineState(descriptor: descriptor)
            } catch { NSLog("[Strata] background effect unavailable: %@", error.localizedDescription) }
            DispatchQueue.main.async {
                pipeline = result
                waiting?.forEach { $0() }
                waiting = nil
            }
        }
    }

    var speed = 1.0
    private var from: Float
    private var to: Float
    private var blend: Float = 1
    private var colors: [SIMD3<Float>]
    private var wanted: [SIMD3<Float>]
    private var time = 40.0
    private var last: CFTimeInterval?

    init(style: Float, colors: [SIMD3<Float>]) { from = style; to = style; self.colors = colors; wanted = colors }

    func show(style: Float, colors next: [SIMD3<Float>]?, animated: Bool) {
        if let next, next.count == 3 { wanted = next }
        if style != to { from = to; to = style; blend = 0 }
        if !animated { colors = wanted; blend = 1; last = nil }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let pipeline = Self.pipeline, view.drawableSize.width > 1, view.drawableSize.height > 1,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = Self.queue?.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        let step = view.isPaused ? 0 : min(0.1, now - (last ?? now))
        last = now
        time = (time + step * speed).truncatingRemainder(dividingBy: 3600)
        blend = min(1, blend + Float(step / 0.9))
        let pull = Float(1 - exp(-step * 3.5))
        for index in colors.indices { colors[index] += (wanted[index] - colors[index]) * pull }
        let eased = blend * blend * (3 - 2 * blend)
        let aspect = Float(view.drawableSize.width / view.drawableSize.height)
        var values: [SIMD4<Float>] = [SIMD4(aspect, Float(time), from, to), SIMD4(eased, 0, 0, 0)]
        for color in colors { values.append(SIMD4(color.x, color.y, color.z, 1)) }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

/// Compiled on the device, so the build machine needs no Metal toolchain.
private enum StrataBackdropShader {
    static let source = """
#include <metal_stdlib>
using namespace metal;
float st_hash(float2 p) {
    float3 q = fract(float3(p.x, p.y, p.x) * 0.1031);
    q = q + dot(q, float3(q.y, q.z, q.x) + 33.33);
    return fract((q.x + q.y) * q.z);
}
float st_noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = st_hash(i);
    float b = st_hash(i + float2(1.0, 0.0));
    float c = st_hash(i + float2(0.0, 1.0));
    float d = st_hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float st_fbm(float2 p) {
    return st_noise(p) * 0.55 + st_noise(p * 2.03 + 17.1) * 0.29 + st_noise(p * 4.11 + 5.7) * 0.16;
}
float3 st_flow(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float n = st_fbm(p * 0.9 + float2(t * 0.05, -t * 0.03));
    float m = st_fbm(p * 1.3 + float2(n * 1.6 - t * 0.04, n * 1.2 + t * 0.05));
    float3 col = mix(deep, mid, smoothstep(0.25, 0.75, m));
    return mix(col, glow, smoothstep(0.55, 0.95, n * 0.5 + m * 0.6) * 0.55);
}
float st_cell(float2 p, float t) {
    float2 i = floor(p);
    float2 f = p - i;
    float best = 1.0;
    for (int y = -1; y < 2; y++) {
        for (int x = -1; x < 2; x++) {
            float2 g = float2(float(x), float(y));
            float h = st_hash(i + g + 41.0) * 6.2831;
            float2 c = g + 0.5 + 0.42 * float2(sin(t + h), cos(t * 0.83 + h * 1.7)) - f;
            best = min(best, dot(c, c));
        }
    }
    return best;
}
float3 st_water(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float2 q = p * 3.1;
    q = q + 0.55 * float2(st_noise(p * 2.3 + t * 0.16), st_noise(p * 2.3 + 9.2 - t * 0.14));
    float one = st_cell(q, t * 0.55);
    float two = st_cell(q * 1.37 + float2(4.7 + t * 0.05, 1.3), t * 0.47 + 2.0);
    float light = pow(clamp(one * two * 2.6, 0.0, 1.0), 1.15);
    light = light + 0.35 * pow(clamp(one * 1.25, 0.0, 1.0), 3.0);
    float swell = st_noise(p * 1.1 + float2(t * 0.06, -t * 0.04));
    float3 col = mix(mid, deep, clamp(p.y * 0.8 + swell * 0.55 - 0.18, 0.0, 1.0));
    float depth = 1.0 - clamp(p.y * 0.55, 0.0, 0.8);
    return col + mix(mid, glow, clamp(light * 1.4, 0.0, 1.0)) * light * 0.95 * depth;
}
float3 st_silk(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float2 q = float2(p.x * 0.8 + p.y * 0.55, p.y * 1.1 - p.x * 0.45);
    float warp = st_noise(q * 1.5 + float2(t * 0.07, t * 0.04)) * 3.4 + st_noise(q * 0.8 - t * 0.05) * 4.6;
    float h = q.y * 7.5 + warp + t * 0.12;
    float fold = 0.5 + 0.5 * sin(h + 0.6 * sin(h));
    float fine = 0.5 + 0.5 * sin(h * 2.7 + warp * 1.5);
    float shine = pow(0.5 + 0.5 * cos(h - 1.1), 18.0);
    float3 col = mix(deep, mid, 0.10 + 0.72 * fold * fold + 0.16 * fine * fold);
    return col + glow * (shine * 0.30 + pow(fine * fold, 5.0) * 0.10);
}
float3 st_glass(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float ribs = 9.0;
    float x = fract(p.x * ribs) - 0.5;
    float2 q = float2(p.x + x * 0.32, p.y);
    float3 col = st_flow(q * 1.25, t * 1.6, deep, mid, glow);
    float edge = smoothstep(0.36, 0.5, abs(x));
    col = col * (1.0 - 0.28 * edge);
    float spec = 1.0 - smoothstep(0.0, 0.10, abs(x + 0.31));
    return col + mix(glow, float3(1.0, 1.0, 1.0), 0.5) * spec * 0.10;
}
float3 st_aurora(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float3 col = deep * (0.55 + 0.30 * p.y);
    for (int i = 0; i < 3; i++) {
        float k = float(i);
        float base = 0.30 + k * 0.13 + 0.16 * st_noise(float2(p.x * 1.5 + k * 7.0 + t * 0.06, t * 0.05 + k)) + 0.05 * sin(p.x * 3.0 + t * 0.2 + k);
        float rays = 0.55 + 0.45 * st_noise(float2(p.x * 13.0 + k * 11.0 - t * 0.15, k + t * 0.1));
        float d = base - p.y;
        float body = smoothstep(-0.05, 0.02, d) * exp(-max(d, 0.0) * 5.5);
        col = col + mix(mid * 1.3, glow, 1.0 - k * 0.35) * body * rays * 0.62;
    }
    return col;
}
float3 st_dust(float2 p, float t, float3 deep, float3 mid, float3 glow) {
    float3 col = st_flow(p * 0.8, t * 0.7, deep * 0.8, mix(deep, mid, 0.6), mix(mid, glow, 0.25));
    for (int i = 0; i < 3; i++) {
        float k = float(i);
        float size = 3.0 + k * 3.5;
        float2 g = p * size + float2(k * 3.7 + 0.2 * sin(t * 0.13 + k), t * (0.05 + 0.035 * k));
        float2 id = floor(g);
        float r = st_hash(id + k * 31.0);
        float2 c = float2(0.3 + 0.4 * st_hash(id + 5.3), 0.3 + 0.4 * st_hash(id + 8.9));
        float d = length(fract(g) - c);
        float radius = 0.05 + 0.17 * r * r;
        float twinkle = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(t * (0.4 + r) + r * 40.0), 2.0);
        col = col + glow * (1.0 - smoothstep(radius * 0.35, radius, d)) * step(0.45, r) * twinkle * (0.42 - 0.09 * k);
    }
    return col;
}
float3 st_style(float style, float2 p, float t, float3 deep, float3 mid, float3 glow) {
    if (style < 0.5) { return st_flow(p, t * 1.5, deep, mid, glow); }
    if (style < 1.5) { return st_water(p, t, deep, mid, glow); }
    if (style < 2.5) { return st_silk(p, t, deep, mid, glow); }
    if (style < 3.5) { return st_glass(p, t, deep, mid, glow); }
    if (style < 4.5) { return st_aurora(p, t, deep, mid, glow); }
    return st_dust(p, t, deep, mid, glow);
}
float3 st_scene(float2 uv, float aspect, float t, float from, float to, float blend, float3 deep, float3 mid, float3 glow) {
    float2 p = float2(uv.x * aspect, uv.y);
    if (aspect < 1.0) { p = float2(uv.x, uv.y / aspect) * 0.62; }
    float3 col = st_style(to, p, t, deep, mid, glow);
    if (blend < 0.999) { col = mix(st_style(from, p, t, deep, mid, glow), col, blend); }
    float2 v = uv - 0.5;
    col = col * (1.0 - 0.55 * dot(v, v));
    return col + (st_hash(uv * 911.0 + fract(t)) - 0.5) * 0.012;
}
struct StVertex { float4 position [[position]]; float2 uv; };
vertex StVertex st_vertex(uint id [[vertex_id]]) {
    float2 p = float2(float((id << 1) & 2), float(id & 2));
    StVertex result;
    result.position = float4(p.x * 2.0 - 1.0, p.y * 2.0 - 1.0, 0.0, 1.0);
    result.uv = float2(p.x, 1.0 - p.y);
    return result;
}
fragment float4 st_fragment(StVertex input [[stage_in]], constant float4 *u [[buffer(0)]]) {
    float3 color = st_scene(input.uv, u[0].x, u[0].y, u[0].z, u[0].w, u[1].x, u[2].xyz, u[3].xyz, u[4].xyz);
    return float4(clamp(color, 0.0, 1.0), 1.0);
}
"""
}

/// The selected game's own background, picture or video, for interfaces that otherwise show its colours.
struct StrataGamePicture: View {
    let app: LCAppModel?
    @ObservedObject var artwork: LiveBoardArtworkStore
    let look: StrataLook
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Shown?
    @State private var settled: String?
    private struct Shown: Equatable {
        let id: String
        let image: UIImage
        static func == (left: Self, right: Self) -> Bool { left.id == right.id }
    }
    private enum Target { case none, pending, picture(Shown) }
    private var key: String? { app.map(liveBoardAppKey) }
    private var target: Target {
        guard let key else { return .none }
        if let image = artwork.image(for: key, kind: .background) { return .picture(Shown(id: "\(key):\(ObjectIdentifier(image).hashValue)", image: image)) }
        return artwork.hasArtwork(for: key, kind: .background) ? .pending : .none
    }
    private var targetID: String {
        switch target { case .none: return "none:" + (key ?? ""); case .pending: return "pending:" + (key ?? ""); case .picture(let item): return item.id }
    }
    private var video: URL? { look.style == .artwork ? key.flatMap { artwork.motionURL(for: $0, kind: .background) } : nil }
    /// Under an effect a still picture shows through as chosen; a video never does.
    private var strength: Double {
        guard shown != nil else { return 0 }
        if look.style == .artwork { return 1 }
        return key.flatMap { artwork.motionURL(for: $0, kind: .background) } == nil ? look.artwork : 0
    }
    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    LiveBoardCrossfadeImage(image: shown?.image, id: shown?.id ?? "", animated: !reduceMotion)
                    if let video, settled == key, !reduceMotion, playing { StrataMotionView(url: video, playing: true, maxPixels: 960).id(video).transition(.identity) }
                    // Keeps names and tiles readable over any picture.
                    Color.black.opacity(0.28)
                }.opacity(strength)
            }
            .clipped().allowsHitTesting(false).accessibilityHidden(true)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: strength)
            .task(id: targetID) {
                switch target {
                case .none: shown = nil
                case .pending: return
                case .picture(let item): shown = item
                }
                // Videos wait until the selection settles.
                try? await Task.sleep(nanoseconds: 450_000_000)
                if !Task.isCancelled { settled = key }
            }
    }
}
