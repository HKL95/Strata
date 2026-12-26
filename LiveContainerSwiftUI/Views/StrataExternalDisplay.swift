import SwiftUI
import UIKit

/// Without this an external screen only mirrors the iPhone. Strata moves its own window to the
/// external screen, laid out for that screen's shape, and leaves a black touchpad on the iPhone.
@MainActor final class StrataExternalDisplay: ObservableObject {
    static let shared = StrataExternalDisplay()
    static let key = "StrataExternalDisplay"
    /// Bigger controls on the TV at the cost of sharpness.
    static let largeKey = "StrataExternalDisplayLarge"
    /// A display is connected but Strata is on the iPhone.
    @Published private(set) var canSend = false
    /// The display as it was before Strata changed it, so apps get it back untouched.
    private var original: (screen: UIScreen, mode: UIScreenMode?, overscan: UIScreen.OverscanCompensation)?

    private weak var external: UIWindowScene?
    /// iOS 27's UISceneAccessoryRegistration. Called by name because the build uses an older SDK.
    private var registration: NSObject?
    private var requesting = false
    /// Holds the request. It has to stay on the iPhone, and Strata's own window moves to the display.
    private var anchor: UIWindow?
    private var remote: UIWindow?
    private var moved: [(window: UIWindow, scene: UIWindowScene, frame: CGRect)] = []
    private var timer: Timer?
    /// Set by "Show on iPhone" until the display is reconnected or the setting changes.
    private var keepOnPhone = false
    private var appRequested: Date?
    private var fittedSize = CGSize.zero

    /// Strata's own window. A window on the external display is never key, so don't rely on that alone.
    static var appWindow: UIWindow? {
        var fallback: UIWindow?
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window: UIWindow in scene.windows {
                if window.isHidden || window.windowLevel != UIWindow.Level.normal || window.rootViewController == nil { continue }
                if window.accessibilityIdentifier == "strata.externalCover" { continue }
                if window.isKeyWindow { return window }
                if fallback == nil { fallback = window }
            }
        }
        return fallback
    }

    private var enabled: Bool { LCUtils.appGroupUserDefault.object(forKey: Self.key) as? Bool ?? true }

    /// Shown in Settings, to tell "no display" apart from "iOS is only mirroring".
    var status: String {
        let state: String
        if !moved.isEmpty { state = "showing on the external display" }
        else if external != nil { state = "display ready, not in use" }
        else if UIScreen.screens.count > 1 { state = "display detected, but iOS is only mirroring it" }
        else { state = "no external display" }
        let request = registration == nil ? "not requested" : requesting ? "requested" : "released for an app"
        return "Status: \(state), \(request). iOS \(UIDevice.current.systemVersion)."
    }

    /// From iOS 27 the system offers an external display only to a screen that asks for it. Asking here,
    /// instead of declaring it in Info.plist, keeps it out of the apps Strata opens.
    func register(retries: Int = 20) {
        guard registration == nil, enabled else { return }
        let phone = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.screen == UIScreen.main && $0.session.role == .windowApplication }
        guard let phone, Self.appWindow != nil else {
            if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.register(retries: retries - 1) }
            }
            return
        }
        let make = NSSelectorFromString("externalNonInteractiveSceneAccessoryWithConfiguration:")
        let add = NSSelectorFromString("registerSceneAccessory:")
        guard let accessoryClass = NSClassFromString("UISceneAccessory") as? NSObject.Type,
              accessoryClass.responds(to: make), UIViewController.instancesRespond(to: add) else { return }

        let holder = UIViewController()
        holder.view.backgroundColor = .clear
        let window = UIWindow(windowScene: phone)
        window.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        window.windowLevel = .normal + 1
        window.isUserInteractionEnabled = false
        window.rootViewController = holder
        window.isHidden = false

        let configuration = UISceneConfiguration(name: nil, sessionRole: UISceneSession.Role(rawValue: "UIWindowSceneSessionRoleExternalDisplayNonInteractive"))
        configuration.delegateClass = StrataExternalSceneDelegate.self
        guard let accessory = accessoryClass.perform(make, with: configuration)?.takeUnretainedValue(),
              let result = holder.perform(add, with: accessory)?.takeUnretainedValue() as? NSObject else {
            window.isHidden = true
            return
        }
        anchor = window
        registration = result
        requesting = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in StrataExternalDisplay.shared.follow() }
        }
    }
    /// While an app is open Strata withdraws its request, so iOS treats the display as if Strata never asked.
    private func request(_ wanted: Bool) {
        guard let registration, requesting != wanted, registration.responds(to: NSSelectorFromString("setEnabled:")) else { return }
        requesting = wanted
        registration.setValue(wanted, forKey: "enabled")
    }
    func connect(_ scene: UIWindowScene) {
        guard scene !== external else { return }
        external = scene
        follow()
    }
    func disconnect(_ scene: UIScene) {
        guard scene === external else { return }
        // Unplugged, rather than withdrawn for an app.
        if requesting { keepOnPhone = false }
        restore()
        external = nil
        publish()
    }
    /// Only Strata's own screens belong on the external display. Call before opening anything else.
    func yieldToApp() {
        guard registration != nil else { return }
        appRequested = Date()
        restore()
        request(false)
    }
    func showOnPhone() { keepOnPhone = true; restore(); publish() }
    func showOnExternal() { keepOnPhone = false; appRequested = nil; follow() }
    private func publish() {
        let next = enabled && external != nil && moved.isEmpty
        if canSend != next { canSend = next }
    }
    func settingChanged() {
        keepOnPhone = false
        register()
        if let external { moved.forEach { fit($0.window, to: external) } }
        follow()
    }

    /// Apps opened inside Strata are drawn in Strata's window, so it stays on the iPhone while one shows.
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
        guard external != nil || !requesting else { return }
        if !enabled { restore(); request(false); return }
        if appOnScreen { appRequested = nil; restore(); request(false); return }
        // Give an app that was just requested time to appear before taking the display back.
        if let requested = appRequested, Date().timeIntervalSince(requested) < 8 { return }
        appRequested = nil
        request(true)
        if keepOnPhone { restore(); return }
        refresh()
        // The display's size can change after the window is attached.
        if let external, external.coordinateSpace.bounds.size != fittedSize { moved.forEach { fit($0.window, to: external) } }
    }
    /// Moves Strata to the display. The timer tries again if the iPhone window isn't ready yet.
    private func refresh() {
        guard let external, enabled else { restore(); return }
        guard moved.isEmpty else { return }
        let phone = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0 !== external && $0.screen == UIScreen.main }
        let windows = phone?.windows.filter { !$0.isHidden && $0.windowLevel == .normal } ?? []
        guard let phone, !windows.isEmpty else { return }
        // Use the display's highest resolution. Apple requires the mode to be set before a window is attached.
        let screen = external.screen
        if original == nil { original = (screen, screen.currentMode, screen.overscanCompensation) }
        if let best = screen.availableModes.max(by: { $0.size.width * $0.size.height < $1.size.width * $1.size.height }),
           best != screen.currentMode {
            screen.currentMode = best
        }
        for window in windows {
            moved.append((window, phone, window.frame))
            window.windowScene = external
            fit(window, to: external)
        }
        let black = UIWindow(windowScene: phone)
        black.rootViewController = StrataRemoteController()
        black.accessibilityIdentifier = "strata.externalCover"
        black.isHidden = false
        remote = black
        UIApplication.shared.isIdleTimerDisabled = true
    }
    /// Draws at the display's own size, which is sharp. "Larger interface" lays out smaller and stretches it.
    private func fit(_ window: UIWindow, to scene: UIWindowScene) {
        scene.screen.overscanCompensation = .none
        let target = scene.coordinateSpace.bounds
        fittedSize = target.size
        let height: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 810 : 430
        let large = LCUtils.appGroupUserDefault.bool(forKey: Self.largeKey)
        let scale = large ? max(1, target.height / height) : 1
        window.transform = .identity
        window.bounds = CGRect(x: 0, y: 0, width: target.width / scale, height: target.height / scale)
        window.center = CGPoint(x: target.midX, y: target.midY)
        window.transform = CGAffineTransform(scaleX: scale, y: scale)
        if #available(iOS 17.0, *) {
            if large { window.traitOverrides.displayScale = scene.screen.scale * scale }
            else { window.traitOverrides.remove(UITraitDisplayScale.self) }
        }
    }
    func restore() {
        for item in moved {
            item.window.transform = .identity
            if #available(iOS 17.0, *) { item.window.traitOverrides.remove(UITraitDisplayScale.self) }
            item.window.windowScene = item.scene
            item.window.frame = item.frame
        }
        if !moved.isEmpty {
            moved.first?.window.makeKeyAndVisible()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        moved.removeAll()
        if let original {
            if let mode = original.mode, original.screen.currentMode != mode { original.screen.currentMode = mode }
            original.screen.overscanCompensation = original.overscan
            self.original = nil
        }
        remote?.isHidden = true
        remote = nil
    }
}

final class StrataExternalSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let scene = scene as? UIWindowScene { StrataExternalDisplay.shared.connect(scene) }
    }
    func sceneDidDisconnect(_ scene: UIScene) { StrataExternalDisplay.shared.disconnect(scene) }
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
