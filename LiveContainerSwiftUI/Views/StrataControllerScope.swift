import SwiftUI
import UIKit

/// Lets a gamepad, or the iPhone touchpad while Strata is on a TV, operate an ordinary panel:
/// the D-pad moves a highlight, A presses, left and right change sliders and choices, B goes back.
@MainActor final class StrataControllerScope: ObservableObject {
    private static var stack: [StrataControllerScope] = []
    /// While a panel is open, the interface behind it must not take the gamepad back.
    static func allows(_ input: LiveBoardControllerInput) -> Bool { stack.last.map { $0.input === input } ?? true }

    static var isOpen: Bool { !stack.isEmpty }

    let input = LiveBoardControllerInput()
    weak var host: UIView?
    var dismiss: (() -> Void)?
    private weak var focused: UIView?
    private var lastRect: CGRect?
    private let ring = StrataFocusRing()

    func begin() {
        if !Self.stack.contains(where: { $0 === self }) { Self.stack.last?.input.stop(); Self.stack.append(self) }
        listen()
    }
    private func listen() {
        input.onCommand = { [weak self] command in self?.handle(command) }
        input.start()
    }
    func end() {
        input.stop(); ring.hide()
        Self.stack.removeAll { $0 === self }
        if let previous = Self.stack.last { previous.listen() }
        else { NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil) }
    }
    func resume() { if Self.stack.last === self { listen() } }

    // MARK: Finding what can be pressed
    private enum Kind { case anchor(StrataFocusAnchor), slider(UISlider), segments(UISegmentedControl), field(UIView), cell(UICollectionView, IndexPath) }
    private struct Target { let view: UIView; let kind: Kind; let rect: CGRect }

    private var container: UIViewController? {
        var responder: UIResponder? = host
        while let current = responder, !(current is UIViewController) { responder = current.next }
        var controller = responder as? UIViewController
        while let parent = controller?.parent { controller = parent }
        return controller
    }
    private func targets(in root: UIView) -> [Target] {
        var result: [Target] = []
        func rect(_ view: UIView) -> CGRect { view.convert(view.bounds, to: nil) }
        func visit(_ view: UIView) {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            if let anchor = view as? StrataFocusAnchor {
                if anchor.usable, anchor.bounds.width > 1 { result.append(Target(view: anchor, kind: .anchor(anchor), rect: rect(anchor))) }
                return
            }
            if let slider = view as? UISlider { if slider.isEnabled { result.append(Target(view: slider, kind: .slider(slider), rect: rect(slider))) }; return }
            if let segments = view as? UISegmentedControl { if segments.isEnabled { result.append(Target(view: segments, kind: .segments(segments), rect: rect(segments))) }; return }
            if view is UITextField || view is UITextView { result.append(Target(view: view, kind: .field(view), rect: rect(view))); return }
            if let list = view as? UICollectionView {
                for cell in list.visibleCells {
                    let before = result.count
                    visit(cell)
                    let found = result.count - before
                    if found == 1, let only = result.last {
                        // A row with one control lights up as a whole.
                        result[before] = Target(view: only.view, kind: only.kind, rect: rect(cell))
                    } else if found == 0, let path = list.indexPath(for: cell), list.delegate?.collectionView?(list, shouldSelectItemAt: path) == true {
                        result.append(Target(view: cell, kind: .cell(list, path), rect: rect(cell)))
                    }
                }
                return
            }
            for child in view.subviews { visit(child) }
        }
        visit(root)
        return result
    }

    // MARK: Commands
    private func handle(_ command: LiveBoardControllerInput.Command) {
        guard let container, let root = container.viewIfLoaded, let window = root.window else { return }
        if let presented = container.presentedViewController, !presented.isBeingDismissed {
            // Something without controller support is on top, such as the photo picker.
            if command == .back, !(presented is UIAlertController) { presented.dismiss(animated: true) }
            return
        }
        if command == .back || command == .menu { goBack(container); return }
        let all = targets(in: root)
        let current = all.first { $0.view === focused }
        if let current { lastRect = current.rect }
        guard let current else {
            // First press, or the highlighted row scrolled away: pick the nearest one.
            let point = lastRect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: window.bounds.midX, y: 0)
            if let nearest = all.min(by: { distance($0.rect, point) < distance($1.rect, point) }) { focus(nearest, in: window) }
            else { scroll(root, down: command != .up) }
            return
        }
        switch command {
        case .confirm: press(current)
        case .left: if !adjust(current, by: -1) { move(from: current, all, dx: -1, dy: 0, window: window, root: root) }
        case .right: if !adjust(current, by: 1) { move(from: current, all, dx: 1, dy: 0, window: window, root: root) }
        case .up: move(from: current, all, dx: 0, dy: -1, window: window, root: root)
        case .down: move(from: current, all, dx: 0, dy: 1, window: window, root: root)
        default: break
        }
    }
    private func distance(_ rect: CGRect, _ point: CGPoint) -> CGFloat { hypot(rect.midX - point.x, rect.midY - point.y) }

    private func goBack(_ container: UIViewController) {
        func stack(_ controller: UIViewController) -> UINavigationController? {
            if let navigation = controller as? UINavigationController, navigation.viewControllers.count > 1 { return navigation }
            for child in controller.children { if let found = stack(child) { return found } }
            return nil
        }
        focused = nil; ring.hide()
        // A pushed settings page inside the launcher closes the same way.
        if let navigation = stack(container) { navigation.popViewController(animated: true) } else { lastRect = nil; dismiss?() }
    }
    private func move(from current: Target, _ all: [Target], dx: CGFloat, dy: CGFloat, window: UIWindow, root: UIView) {
        let start = current.rect
        var best: (target: Target, score: CGFloat)?
        for target in all where target.view !== current.view {
            let x = target.rect.midX - start.midX, y = target.rect.midY - start.midY
            let forward = dx != 0 ? x * dx : y * dy
            let sideways = dx != 0 ? abs(y) : abs(x)
            guard forward > 4 else { continue }
            if dx != 0, sideways > max(start.height, target.rect.height) * 0.6 { continue }
            let score = forward + (dx != 0 ? sideways * 2 : sideways * 0.35)
            if best == nil || score < best!.score { best = (target, score) }
        }
        if let best { focus(best.target, in: window); return }
        // Long lists only build the rows on screen: scroll, then look again.
        guard dy != 0, scroll(root, down: dy > 0) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, weak root, weak window] in
            guard let self, let root, let window else { return }
            let fresh = self.targets(in: root)
            guard let now = fresh.first(where: { $0.view === current.view }) else { return }
            let next = fresh.filter { ($0.rect.midY - now.rect.midY) * dy > 4 }.min { abs($0.rect.midY - now.rect.midY) < abs($1.rect.midY - now.rect.midY) }
            if let next { self.focus(next, in: window) }
        }
    }
    private func focus(_ target: Target, in window: UIWindow) {
        focused = target.view; lastRect = target.rect
        reveal(target.view, rect: target.rect)
        ring.show(around: target.view, wholeRow: abs(target.rect.width - target.view.bounds.width) > 1, in: window)
    }
    private func enclosingScroll(_ view: UIView) -> UIScrollView? {
        var parent = view.superview
        while let current = parent {
            if let scroll = current as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1 { return scroll }
            parent = current.superview
        }
        return nil
    }
    private func reveal(_ view: UIView, rect: CGRect) {
        guard let scroll = enclosingScroll(view) else { return }
        let row = scroll.convert(rect, from: nil)
        let area = scroll.bounds.inset(by: scroll.adjustedContentInset).insetBy(dx: 0, dy: 24)
        var offset = scroll.contentOffset.y
        if row.minY < area.minY { offset -= area.minY - row.minY } else if row.maxY > area.maxY { offset += row.maxY - area.maxY } else { return }
        set(scroll, offset)
    }
    private func set(_ scroll: UIScrollView, _ offset: CGFloat) {
        let low = -scroll.adjustedContentInset.top
        let high = max(low, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(high, max(low, offset))), animated: true)
    }
    @discardableResult private func scroll(_ root: UIView, down: Bool) -> Bool {
        func find(_ view: UIView) -> UIScrollView? {
            guard !view.isHidden else { return nil }
            if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1 { return scroll }
            for child in view.subviews { if let found = find(child) { return found } }
            return nil
        }
        guard let scroll = focused.flatMap({ enclosingScroll($0) }) ?? find(root) else { return false }
        set(scroll, scroll.contentOffset.y + (down ? 1 : -1) * scroll.bounds.height * 0.4)
        return true
    }
    private func press(_ target: Target) {
        switch target.kind {
        case .anchor(let anchor): anchor.confirm?()
        case .slider: break
        case .segments: _ = adjust(target, by: 1, wraps: true)
        case .field(let field): field.becomeFirstResponder()
        case .cell(let list, let path):
            list.selectItem(at: path, animated: true, scrollPosition: [])
            list.delegate?.collectionView?(list, didSelectItemAt: path)
        }
    }
    private func adjust(_ target: Target, by direction: Int, wraps: Bool = false) -> Bool {
        switch target.kind {
        case .anchor(let anchor):
            guard let adjust = anchor.adjust else { return false }
            adjust(direction); return true
        case .slider(let slider):
            slider.setValue(slider.value + Float(direction) * (slider.maximumValue - slider.minimumValue) / 20, animated: true)
            slider.sendActions(for: .valueChanged); return true
        case .segments(let control):
            let count = control.numberOfSegments
            guard count > 0 else { return true }
            let next = control.selectedSegmentIndex + direction
            let index = wraps ? (next + count) % count : min(count - 1, max(0, next))
            if index != control.selectedSegmentIndex { control.selectedSegmentIndex = index; control.sendActions(for: .valueChanged) }
            return true
        default: return false
        }
    }
}

/// The highlight. It follows its control while the list scrolls, and never takes touches.
private final class StrataFocusRing: UIView {
    private weak var target: UIView?
    private var wholeRow = false
    private var link: CADisplayLink?
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = UIColor.white.withAlphaComponent(0.08)
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 2.5
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.35; layer.shadowRadius = 6; layer.shadowOffset = .zero
    }
    required init?(coder: NSCoder) { fatalError() }
    private var targetRect: CGRect? {
        guard let target, target.window != nil else { return nil }
        var view = target
        if wholeRow {
            var parent: UIView? = target
            while let current = parent, !(current is UICollectionViewCell) { parent = current.superview }
            view = parent ?? target
        }
        return view.convert(view.bounds, to: nil).insetBy(dx: wholeRow ? 2 : -5, dy: wholeRow ? 2 : -5)
    }
    func show(around view: UIView, wholeRow: Bool, in window: UIWindow) {
        let moving = superview === window && target != nil
        target = view; self.wholeRow = wholeRow
        guard let rect = targetRect else { hide(); return }
        window.addSubview(self)
        let place = { self.frame = rect; self.layer.cornerRadius = min(14, rect.height / 2) }
        if moving && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: place)
        } else { place() }
        if link == nil {
            let link = CADisplayLink(target: StrataLinkProxy(self), selector: #selector(StrataLinkProxy.tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }
    func hide() { link?.invalidate(); link = nil; target = nil; removeFromSuperview() }
    fileprivate func follow() {
        guard let rect = targetRect else { hide(); return }
        guard layer.animation(forKey: "position") == nil, abs(rect.midY - frame.midY) > 0.5 || abs(rect.midX - frame.midX) > 0.5 else { return }
        frame = rect
    }
}
private final class StrataLinkProxy: NSObject {
    weak var ring: StrataFocusRing?
    init(_ ring: StrataFocusRing) { self.ring = ring }
    @MainActor @objc func tick() { ring?.follow() }
}

/// Marks a SwiftUI control so the controller can find and operate it.
final class StrataFocusAnchor: UIView {
    var confirm: (() -> Void)?
    var adjust: ((Int) -> Void)?
    var usable = true
}
private struct StrataFocusAnchorView: UIViewRepresentable {
    let confirm: () -> Void
    var adjust: ((Int) -> Void)? = nil
    @Environment(\.isEnabled) private var enabled
    func makeUIView(context: Context) -> StrataFocusAnchor {
        let view = StrataFocusAnchor(); view.isUserInteractionEnabled = false; view.isAccessibilityElement = false
        return view
    }
    func updateUIView(_ view: StrataFocusAnchor, context: Context) { view.confirm = confirm; view.adjust = adjust; view.usable = enabled }
}

/// Any button style, plus controller support.
struct StrataFocusStyle<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let base: Base
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(base).background(StrataFocusAnchorView(confirm: { configuration.trigger() }))
    }
}
extension PrimitiveButtonStyle where Self == StrataFocusStyle<PlainButtonStyle> {
    static var strataPlain: Self { StrataFocusStyle(base: PlainButtonStyle()) }
}
extension PrimitiveButtonStyle where Self == StrataFocusStyle<DefaultButtonStyle> {
    static var strataDefault: Self { StrataFocusStyle(base: DefaultButtonStyle()) }
}
private struct StrataFocusToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).background(StrataFocusAnchorView(confirm: { configuration.isOn.toggle() }))
    }
}

extension View {
    /// Controller support for something that isn't a button. `adjust` receives -1 or 1.
    func strataFocusable(confirm: @escaping () -> Void, adjust: ((Int) -> Void)? = nil) -> some View {
        background(StrataFocusAnchorView(confirm: confirm, adjust: adjust))
    }
    /// Makes a whole panel usable with a controller.
    func strataControllerPanel(dismiss: (() -> Void)? = nil) -> some View { modifier(StrataControllerPanel(customDismiss: dismiss)) }
}

private struct StrataControllerPanel: ViewModifier {
    let customDismiss: (() -> Void)?
    @StateObject private var scope = StrataControllerScope()
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content
            .buttonStyle(.strataDefault)
            .toggleStyle(StrataFocusToggleStyle())
            .background(StrataScopeHost(scope: scope))
            .onAppear { scope.dismiss = { if let customDismiss { customDismiss() } else { dismiss() } }; scope.begin() }
            .onDisappear { scope.end() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in scope.resume() }
    }
}
private struct StrataScopeHost: UIViewRepresentable {
    let scope: StrataControllerScope
    func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; scope.host = view; return view }
    func updateUIView(_ view: UIView, context: Context) { scope.host = view }
}

/// A menu picker that a controller can also change with left and right.
struct StrataPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let name: (Value) -> String
    init(_ title: String, selection: Binding<Value>, options: [Value], name: @escaping (Value) -> String) {
        self.title = title; _selection = selection; self.options = options; self.name = name
    }
    var body: some View {
        Picker(title, selection: $selection) { ForEach(options, id: \.self) { Text(name($0)).tag($0) } }
            .pickerStyle(.menu)
            .strataFocusable(confirm: { step(1) }, adjust: { step($0) })
    }
    private func step(_ delta: Int) {
        guard !options.isEmpty else { return }
        let index = options.firstIndex(of: selection) ?? 0
        selection = options[(index + delta + options.count) % options.count]
    }
}

/// A row that opens another page, by touch or controller.
struct StrataPageLink<Label: View, Page: View>: View {
    @ViewBuilder let page: () -> Page
    @ViewBuilder let label: () -> Label
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack {
                label()
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.strataPlain)
        .background(NavigationLink(isActive: $open) { page() } label: { EmptyView() }.hidden())
    }
}
