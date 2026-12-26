import SwiftUI
import UIKit

/// How Strata's own full-screen interfaces rotate. Apps keep their own rotation.
enum StrataRotation: String, CaseIterable, Identifiable {
    case automatic, landscape, portrait
    static let key = "StrataRotation"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .landscape: return "Landscape"
        case .portrait: return "Portrait"
        }
    }
    var mask: UIInterfaceOrientationMask {
        switch self {
        case .automatic: return .allButUpsideDown
        case .landscape: return .landscape
        case .portrait: return .portrait
        }
    }
}

@MainActor enum LiveBoardOrientation {
    static var mask: UIInterfaceOrientationMask = .allButUpsideDown
    static var owner: UUID?
    /// When an app last started opening; its rotation must not switch interfaces behind it.
    static var releasedAt = Date.distantPast
    static func allows(_ mask: UIInterfaceOrientationMask, _ orientation: UIInterfaceOrientation) -> Bool {
        switch orientation {
        case .portrait: return mask.contains(.portrait)
        case .portraitUpsideDown: return mask.contains(.portraitUpsideDown)
        case .landscapeLeft: return mask.contains(.landscapeLeft)
        case .landscapeRight: return mask.contains(.landscapeRight)
        default: return true
        }
    }
    static func apply(_ next: UIInterfaceOrientationMask, window: UIWindow?) {
        let changed = mask != next
        mask = next
        // The external display has no rotation of its own.
        guard let scene = window?.windowScene, scene.session.role == .windowApplication else { return }
        if #available(iOS 16.0, *) {
            // Always report the change: an app that just closed may have left another rotation behind.
            var controller = window?.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
            guard changed || !allows(next, scene.interfaceOrientation) else { return }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: next)) { _ in }
        } else { UIViewController.attemptRotationToDeviceOrientation() }
    }
    /// Lets an app that is about to open rotate freely.
    static func release(window: UIWindow?) {
        owner = nil
        releasedAt = Date()
        apply(.allButUpsideDown, window: window)
    }
}

/// Holds the rotation for the interface it sits in, and asks again whenever Strata comes back: opening an
/// app releases the rotation, and iOS ignores requests made while the app is still closing.
struct LiveBoardOrientationLock: UIViewRepresentable {
    let mask: UIInterfaceOrientationMask
    final class WindowObserver: UIView {
        let token = UUID()
        var requestedMask: UIInterfaceOrientationMask?
        private var observers: [NSObjectProtocol] = []
        private var checking = false

        func apply() {
            guard let window, let requestedMask else { return }
            LiveBoardOrientation.owner = token
            LiveBoardOrientation.apply(requestedMask, window: window)
        }
        /// Applies now, then checks a few times that iOS really rotated.
        func applyUntilSettled(attempts: Int = 4) {
            guard window != nil, let requestedMask else { return }
            if !appIsOpen { apply() }
            guard attempts > 0, !checking else { return }
            checking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                self.checking = false
                guard let scene = self.window?.windowScene, scene.session.role == .windowApplication else { return }
                if self.appIsOpen || !LiveBoardOrientation.allows(requestedMask, scene.interfaceOrientation) {
                    self.applyUntilSettled(attempts: attempts - 1)
                }
            }
        }
        private var appIsOpen: Bool {
            if #available(iOS 16.0, *) { return MultitaskDockManager.immersiveOrientationActive }
            return false
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            guard window != nil else { return }
            for name in [UIApplication.didBecomeActiveNotification, LiveBoardControllerInput.resumeNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.applyUntilSettled() }
                })
            }
            applyUntilSettled()
        }
    }
    func makeUIView(context: Context) -> WindowObserver { WindowObserver() }
    func updateUIView(_ view: WindowObserver, context: Context) {
        guard view.requestedMask != mask else { return }
        view.requestedMask = mask
        DispatchQueue.main.async { [weak view] in view?.applyUntilSettled() }
    }
    static func dismantleUIView(_ view: WindowObserver, coordinator: ()) {
        guard LiveBoardOrientation.owner == view.token else { return }
        LiveBoardOrientation.release(window: view.window)
    }
}
/// The rotation chosen in Settings. `free` lets an app that is opening pick its own.
struct StrataRotationLock: View {
    var free = false
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    var body: some View { LiveBoardOrientationLock(mask: free ? .allButUpsideDown : rotation.mask) }
}
struct StrataRotationPicker: View {
    @AppStorage(StrataRotation.key, store: LCUtils.appGroupUserDefault) private var rotation = StrataRotation.automatic
    var body: some View {
        StrataPicker("Screen rotation", selection: $rotation, options: StrataRotation.allCases) { $0.title }
            .accessibilityIdentifier("strata.rotation")
    }
}

extension UIScreen {
    /// The launcher window's present size, wherever it is shown.
    @MainActor static var strataLauncherSize: CGSize? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return (windows.first { $0.isKeyWindow && $0.windowLevel == .normal } ?? windows.first { $0.windowLevel == .normal && $0.bounds.width > 100 })?.bounds.size
    }
}
