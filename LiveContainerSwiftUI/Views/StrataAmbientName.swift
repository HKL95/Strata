import SwiftUI
import UIKit

/// Remembers where the controls are, so the name in the background can stay clear of them.
@MainActor enum StrataOccupied {
    private static let views = NSHashTable<UIView>.weakObjects()
    static func add(_ view: UIView) { views.add(view) }
    static func rects(in window: UIWindow) -> [CGRect] {
        views.allObjects.filter { $0.window === window && $0.bounds.width > 1 }.map { $0.convert($0.bounds, to: nil) }
    }
}
private struct StrataOccupiedMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; StrataOccupied.add(view); return view }
    func updateUIView(_ view: UIView, context: Context) {}
}
extension View {
    /// Keeps the background name away from this part of the screen.
    func strataOccupied() -> some View { background(StrataOccupiedMarker()) }
}

/// The home name as part of the background: it surfaces softly in a free spot, drifts, dissolves,
/// and later returns somewhere else. If something moves over it, it leaves early.
struct StrataAmbientName: View {
    let name: StrataHomeName
    /// Colours of the background behind it, for the "Match background" finish.
    var tint: [Color]? = nil
    var playing = true
    /// Off in previews, where the launcher's own controls don't matter.
    var avoidsControls = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Appearance?
    @State private var probe = StrataProbe()

    private struct Appearance: Equatable { let center: CGPoint; let size: CGFloat; let start: Date; var leave: Date }
    private static let entering = 2.4, leaving = 2.4
    private struct Trigger: Equatable { let name: StrataHomeName; let playing: Bool }

    var body: some View {
        ZStack {
            StrataProbeView(probe: probe)
            if let shown, playing {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in letters(shown, now: context.date) }
                    .position(shown.center)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Trigger(name: name, playing: playing)) { await run() }
    }

    // MARK: When and where
    private func run() async {
        shown = nil
        guard playing, !name.text.isEmpty else { return }
        await pause(avoidsControls ? 1.2 : 0.2)
        while !Task.isCancelled {
            guard let spot = findSpot() else { await pause(2); continue }
            let start = Date()
            shown = Appearance(center: spot.center, size: spot.size, start: start, leave: start.addingTimeInterval(Self.entering + Double.random(in: 5...9)))
            while !Task.isCancelled, let current = shown, Date() < current.leave.addingTimeInterval(Self.leaving) {
                if Date() < current.leave, covered(spot.rect) { shown?.leave = Date() }
                await pause(0.3)
            }
            shown = nil
            await pause(avoidsControls ? Double.random(in: 2...6) : 0.6)
        }
    }
    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    private func occupied() -> [CGRect] {
        guard avoidsControls, let view = probe.view, let window = view.window else { return [] }
        return StrataOccupied.rects(in: window).map { view.convert($0, from: nil) }
    }
    private func covered(_ rect: CGRect) -> Bool { occupied().contains { $0.intersects(rect) } }
    private func findSpot() -> (center: CGPoint, size: CGFloat, rect: CGRect)? {
        guard let view = probe.view, let window = view.window, view.bounds.width > 40 else { return nil }
        let safe = avoidsControls ? window.safeAreaInsets : .zero
        let area = view.bounds.inset(by: safe).insetBy(dx: 14, dy: 14)
        let blocked = occupied()
        // Large first, then smaller until it fits somewhere free.
        for factor in [0.12, 0.09, 0.07, 0.05] as [CGFloat] {
            let size = min(84, max(20, view.bounds.width * factor))
            // Room for the drift, the wave and the glow.
            let need = CGSize(width: name.width(size) + 28, height: size * 1.7)
            guard need.width < area.width, need.height < area.height else { continue }
            for _ in 0..<40 {
                let x = CGFloat.random(in: area.minX...(area.maxX - need.width)), y = CGFloat.random(in: area.minY...(area.maxY - need.height))
                let rect = CGRect(x: x, y: y, width: need.width, height: need.height)
                if !blocked.contains(where: { $0.intersects(rect) }) { return (CGPoint(x: rect.midX, y: rect.midY), size, rect) }
            }
        }
        return nil
    }

    // MARK: Drawing
    private func smooth(_ value: Double) -> Double { let x = min(1, max(0, value)); return x * x * (3 - 2 * x) }
    private func letters(_ item: Appearance, now: Date) -> some View {
        let time = now.timeIntervalSince(item.start), left = now.timeIntervalSince(item.leave)
        let pieces = name.pieces
        let haze = max(1 - smooth(time / 1.9), smooth(left / 2.1))
        let pulse = 0.5 + 0.5 * sin(time * 1.7)
        let glow = name.motion == .glow ? pulse : 0.35
        let colors = name.colors(tint)
        let drift = reduceMotion ? 0 : (time - 5) * 0.9
        return HStack(spacing: 0) {
            ForEach(pieces.indices, id: \.self) { index in
                Text(pieces[index]).font(name.uiFont(item.size))
                    .opacity(opacity(index, pieces.count, time: time, left: left))
                    .offset(y: lift(index, time: time, left: left, size: item.size))
            }
        }
        .foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
        .fixedSize()
        .blur(radius: CGFloat(haze) * item.size * 0.16)
        .shadow(color: colors[0].opacity(0.55 * glow), radius: item.size * 0.28)
        .shadow(color: .black.opacity(0.22), radius: item.size * 0.12, y: 2)
        .offset(x: CGFloat(max(-8, min(8, drift))))
    }
    /// Each letter arrives and leaves a moment after the one before it.
    private func opacity(_ index: Int, _ count: Int, time: Double, left: Double) -> Double {
        let delay = min(0.09, 1.1 / Double(max(1, count))) * Double(index)
        let arrived = smooth((time - delay) / 1.2)
        let gone = smooth((left - delay * 0.7) / 1.3)
        var strength = 0.62
        if name.motion == .shimmer, !reduceMotion {
            let sweep = (time / 3.4).truncatingRemainder(dividingBy: 1) * 1.6 - 0.3
            let distance = Double(index) / Double(max(1, count - 1)) - sweep
            strength += 0.36 * exp(-distance * distance * 45)
        }
        return strength * arrived * (1 - gone)
    }
    private func lift(_ index: Int, time: Double, left: Double, size: CGFloat) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let rise = (1 - smooth((time - Double(index) * 0.06) / 1.6)) * 0.22
        let float = smooth(left / 2) * -0.16
        let wave = name.motion == .wave ? sin(time * 2 - Double(index) * 0.5) * 0.09 : 0
        return size * CGFloat(rise + float + wave)
    }
}
private final class StrataProbe { weak var view: UIView? }
private struct StrataProbeView: UIViewRepresentable {
    let probe: StrataProbe
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; probe.view = view; return view }
    func updateUIView(_ view: UIView, context: Context) { probe.view = view }
}
