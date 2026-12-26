import SwiftUI

/// The parts of Cinematic and Big Picture that can be dragged and pinched into place.
enum StrataLayoutItem: String, CaseIterable, Identifiable {
    case games, title, play, name
    var id: String { rawValue }
    var label: String {
        switch self {
        case .games: return "Games"
        case .title: return "Title"
        case .play: return "Play button"
        case .name: return "Home name"
        }
    }
}

/// Frame and grab area around one part while arranging.
struct StrataLayoutHandle: ViewModifier {
    static let canvas = "console.canvas"
    let item: StrataLayoutItem
    let active: Bool
    @Binding var selected: StrataLayoutItem
    /// Receives the part's frame when the drag began, and how far the finger moved.
    let moved: (StrataLayoutItem, CGRect, CGSize) -> Void
    let ended: () -> Void
    @State private var start: CGRect?

    func body(content: Content) -> some View {
        content.allowsHitTesting(!active).overlay { if active { GeometryReader { proxy in frame(proxy) } } }
    }
    private func frame(_ proxy: GeometryProxy) -> some View {
        let chosen = selected == item
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return shape.fill(Color.white.opacity(chosen ? 0.10 : 0.03))
            .overlay(shape.strokeBorder(Color.white.opacity(chosen ? 1 : 0.5), style: StrokeStyle(lineWidth: chosen ? 2 : 1.2, dash: chosen ? [] : [6, 5])))
            .contentShape(Rectangle())
            .padding(-6)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.canvas))
                .onChanged { value in
                    if start == nil { start = proxy.frame(in: .named(Self.canvas)); selected = item }
                    if let start { moved(item, start, value.translation) }
                }
                .onEnded { _ in start = nil; ended() })
            .accessibilityElement().accessibilityLabel(item.label).accessibilityIdentifier("layout.handle." + item.rawValue)
    }
}

/// Lines that appear when a dragged part snaps to the middle of the screen.
struct StrataLayoutGuides: View {
    let vertical: Bool
    let horizontal: Bool
    var body: some View {
        ZStack {
            if vertical { Rectangle().fill(Color.yellow.opacity(0.9)).frame(width: 1).frame(maxHeight: .infinity) }
            if horizontal { Rectangle().fill(Color.yellow.opacity(0.9)).frame(height: 1).frame(maxWidth: .infinity) }
        }.allowsHitTesting(false)
    }
}

struct StrataLayoutToolbar: View {
    let landscape: Bool
    let selected: StrataLayoutItem
    let scale: Double
    let resize: (Double) -> Void
    let reset: () -> Void
    let done: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button("Reset", action: reset).accessibilityIdentifier("layout.reset")
                Spacer(minLength: 4)
                sizer
                Spacer(minLength: 4)
                Button("Done", action: done).fontWeight17(.bold).accessibilityIdentifier("console.layout.done")
            }
            .font(.system(size: 16, weight: .medium)).buttonStyle(.plain)
            .padding(.horizontal, 18).frame(height: 46).frame(maxWidth: 460)
            .liveBoardGlass(radius: 23, interactive: false)
            Text((landscape ? "Landscape" : "Portrait") + " layout · drag to move, pinch to resize")
                .font(.caption).foregroundStyle(.white.opacity(0.8)).shadow(radius: 3)
        }
    }
    private var sizer: some View {
        HStack(spacing: 8) {
            Button { resize(1 / 1.06) } label: { Image(systemName: "minus").frame(width: 32, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Smaller")
            Text("\(selected.label) \(Int((scale * 100).rounded()))%").font(.system(size: 13, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Button { resize(1.06) } label: { Image(systemName: "plus").frame(width: 32, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Larger")
        }
    }
}
private extension View {
    @ViewBuilder func fontWeight17(_ weight: Font.Weight) -> some View { if #available(iOS 16.0, *) { fontWeight(weight) } else { self } }
}
