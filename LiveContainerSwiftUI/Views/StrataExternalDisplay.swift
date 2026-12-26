import SwiftUI
import UIKit

/// Test version. Declaring an external display scene in Info.plist also affected launched apps, so this
/// moves Strata's own window with the older UIScreen API, which runs only inside Strata's process.
@MainActor final class StrataExternalDisplay: ObservableObject {
    static let shared = StrataExternalDisplay()
    static let key = "StrataExternalDisplay"
    /// Bigger controls on the TV at the cost of sharpness.
    static let largeKey = "StrataExternalDisplayLarge"
    /// A display is connected but Strata is on the iPhone.
    @Published private(set) var canSend = false

    private var moved: [(window: UIWindow, scene: UIWindowScene?, frame: CGRect)] = []
    private var remote: UIWindow?
    private var timer: Timer?
    private var keepOnPhone = false
    private var appRequested: Date?
    private var fittedSize = CGSize.zero
    private var result = "not tried"

    private var enabled: Bool { LCUtils.appGroupUserDefault.object(forKey: Self.key) as? Bool ?? true }
    private var external: UIScreen? { UIScreen.screens.first { $0 != UIScreen.main } }

    var status: String {
        "Test: \(UIScreen.screens.count) screen(s), \(moved.isEmpty ? "Strata is on the iPhone" : "Strata was moved"), last try: \(result). iOS \(UIDevice.current.systemVersion)."
    }

    func start() {
        guard timer == nil else { return }
        NotificationCenter.default.addObserver(forName: UIScreen.didDisconnectNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in StrataExternalDisplay.shared.disconnected() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in StrataExternalDisplay.shared.follow() }
        }
    }
    private func disconnected() { keepOnPhone = false; result = "not tried"; restore() }
    /// Only Strata's own screens belong on the external display. Call before opening anything else.
    func yieldToApp() {
        guard external != nil else { return }
        appRequested = Date()
        restore()
    }
    func showOnPhone() { keepOnPhone = true; restore(); publish() }
    func showOnExternal() { keepOnPhone = false; appRequested = nil; result = "not tried"; follow() }
    private func publish() {
        let next = enabled && external != nil && moved.isEmpty
        if canSend != next { canSend = next }
    }
    func settingChanged() {
        keepOnPhone = false; result = "not tried"
        if let external { moved.forEach { fit($0.window, to: external) } }
        follow()
    }

    private var appOnScreen: Bool {
        if StrataWebGame.isOpen { return true }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.contains(where: Self.showsHostedApp)
    }
    private static func showsHostedApp(_ window: UIWindow) -> Bool {
        var controller = window.rootViewController
        while let next = controller?.presentedViewController {
            if NSStringFromClass(type(of: next)) == "DecoratedAppSceneViewController" { return true }
            controller = next
        }
        func visible(_ view: UIView) -> Bool {
            if NSStringFromClass(type(of: view)) == "VirtualWindowsHostView" { return view.subviews.contains { !$0.isHidden } }
            return view.subviews.contains(where: visible)
        }
        return visible(window)
    }
    private func follow() {
        defer { publish() }
        guard let external, enabled, !keepOnPhone else { restore(); return }
        if appOnScreen { appRequested = nil; restore(); return }
        if let requested = appRequested, Date().timeIntervalSince(requested) < 8 { return }
        appRequested = nil
        if !moved.isEmpty {
            if external.bounds.size != fittedSize { moved.forEach { fit($0.window, to: external) } }
        } else if result != "iOS refused the move" {
            move(to: external)
        }
    }
    private func move(to screen: UIScreen) {
        guard UIApplication.shared.applicationState == .active,
              let phone = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.screen == UIScreen.main }) else { return }
        let windows = phone.windows.filter { !$0.isHidden && $0.windowLevel == .normal }
        guard !windows.isEmpty else { return }
        if let best = screen.availableModes.max(by: { $0.size.width * $0.size.height < $1.size.width * $1.size.height }), best != screen.currentMode {
            screen.currentMode = best
        }
        for window in windows {
            moved.append((window, window.windowScene, window.frame))
            window.screen = screen
        }
        // Never black out the iPhone unless the window really went to the other screen.
        guard moved.allSatisfy({ $0.window.screen == screen }) else { restore(); result = "iOS refused the move"; return }
        result = "moved"
        moved.forEach { fit($0.window, to: screen) }
        let black = UIWindow(windowScene: phone)
        black.rootViewController = StrataRemoteController()
        black.isHidden = false
        remote = black
        UIApplication.shared.isIdleTimerDisabled = true
    }
    /// Draws at the display's own size, which is sharp. "Larger interface" lays out smaller and stretches it.
    private func fit(_ window: UIWindow, to screen: UIScreen) {
        screen.overscanCompensation = .none
        let target = screen.bounds
        fittedSize = target.size
        let height: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 810 : 430
        let large = LCUtils.appGroupUserDefault.bool(forKey: Self.largeKey)
        let scale = large ? max(1, target.height / height) : 1
        window.transform = .identity
        window.bounds = CGRect(x: 0, y: 0, width: target.width / scale, height: target.height / scale)
        window.center = CGPoint(x: target.midX, y: target.midY)
        window.transform = CGAffineTransform(scaleX: scale, y: scale)
        if #available(iOS 17.0, *) {
            if large { window.traitOverrides.displayScale = screen.scale * scale }
            else { window.traitOverrides.remove(UITraitDisplayScale.self) }
        }
    }
    func restore() {
        for item in moved {
            item.window.transform = .identity
            if #available(iOS 17.0, *) { item.window.traitOverrides.remove(UITraitDisplayScale.self) }
            item.window.screen = UIScreen.main
            item.window.windowScene = item.scene
            item.window.frame = item.frame
        }
        if !moved.isEmpty {
            moved.first?.window.makeKeyAndVisible()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        moved.removeAll()
        remote?.isHidden = true
        remote = nil
    }
}

/// Black iPhone screen that doubles as a touchpad for the interfaces with controller navigation.
private final class StrataRemoteController: UIViewController {
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    private var texts: [UIView] = []
    private var asleep = false
    /// The touch that wakes the screen does nothing else.
    private var waking = false
    private var sleepTimer: DispatchWorkItem?

    private func stayAwake() {
        sleepTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.asleep = true
            UIView.animate(withDuration: 0.4) { self?.texts.forEach { $0.alpha = 0 } }
        }
        sleepTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if asleep {
            asleep = false; waking = true
            texts.forEach { $0.alpha = 1 }
        } else if event?.allTouches?.allSatisfy({ $0.phase == .began }) == true {
            waking = false
        }
        stayAwake()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        for direction in [UISwipeGestureRecognizer.Direction.left, .right, .up, .down] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            view.addGestureRecognizer(swipe)
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(confirm))
        let twoFingers = UITapGestureRecognizer(target: self, action: #selector(back))
        twoFingers.numberOfTouchesRequired = 2
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(options(_:)))
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(twoFingers)
        view.addGestureRecognizer(hold)

        let hint = UILabel()
        hint.text = "Showing on external display\nSwipe to move · Tap to open · Hold for options · Two-finger tap to go back"
        hint.numberOfLines = 0
        hint.textAlignment = .center
        hint.textColor = UIColor(white: 0.3, alpha: 1)
        hint.font = .preferredFont(forTextStyle: .footnote)

        let show = UIButton(type: .system)
        show.setTitle("Show on iPhone", for: .normal)
        show.tintColor = UIColor(white: 0.4, alpha: 1)
        show.addTarget(self, action: #selector(showOnPhone), for: .touchUpInside)

        for item in [hint, show] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        texts = [hint, show]
        stayAwake()
        NSLayoutConstraint.activate([
            hint.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            hint.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -48),
            show.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            show.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
        ])
    }
    private func send(_ command: LiveBoardControllerInput.Command) {
        guard !waking else { return }
        LiveBoardControllerInput.current?.onCommand?(command)
    }
    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        switch gesture.direction {
        case .left: send(.left)
        case .right: send(.right)
        case .up: send(.up)
        default: send(.down)
        }
    }
    @objc private func confirm() { send(.confirm) }
    @objc private func back() { send(.back) }
    @objc private func options(_ gesture: UILongPressGestureRecognizer) { if gesture.state == .began { send(.details) } }
    @objc private func showOnPhone() { StrataExternalDisplay.shared.showOnPhone() }
}
