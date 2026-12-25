import SwiftUI
import UIKit
import WebKit

/// Plays a web game full screen inside Strata. Website storage persists, so in-browser saves are kept.
@MainActor enum StrataWebGame {
    private(set) static var isOpen = false

    static func isWebAddress(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") }

    static func open(_ url: URL) throws {
        StrataExternalDisplay.shared.yieldToApp()
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.first { $0.isKeyWindow }
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard let top, !isOpen else { throw "Close the current window before opening this game." }
        isOpen = true
        LiveBoardControllerInput.suspended = true
        // Release the gamepad so the game receives it.
        NotificationCenter.default.post(name: LiveBoardControllerInput.pauseNotification, object: nil)
        let previous = LiveBoardOrientation.mask
        LiveBoardOrientation.apply(.allButUpsideDown, window: window)
        let game = StrataWebGameController(url: url) {
            isOpen = false
            LiveBoardControllerInput.suspended = false
            LiveBoardOrientation.apply(previous, window: window)
            NotificationCenter.default.post(name: LiveBoardControllerInput.resumeNotification, object: nil)
        }
        game.modalPresentationStyle = .fullScreen
        top.present(game, animated: true)
    }
}

private final class StrataWebGameController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let url: URL
    private var closed: (() -> Void)?
    private var web: WKWebView!

    init(url: URL, closed: @escaping () -> Void) {
        self.url = url; self.closed = closed
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: view.bounds, configuration: configuration)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.navigationDelegate = self
        web.uiDelegate = self
        view.addSubview(web)
        web.load(URLRequest(url: url))

        let menu = UIButton(type: .system)
        menu.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        menu.tintColor = .white
        menu.alpha = 0.45
        menu.accessibilityLabel = "Game menu"
        menu.showsMenuAsPrimaryAction = true
        menu.menu = UIMenu(children: [
            UIAction(title: "Reload", image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in self?.reload() },
            UIAction(title: "Close game", image: UIImage(systemName: "xmark"), attributes: .destructive) { [weak self] _ in self?.close() },
        ])
        menu.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(menu)
        NSLayoutConstraint.activate([
            menu.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            menu.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 4),
            menu.widthAnchor.constraint(equalToConstant: 36),
            menu.heightAnchor.constraint(equalToConstant: 36),
        ])
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); UIApplication.shared.isIdleTimerDisabled = true }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil, let closed else { return }
        self.closed = nil
        UIApplication.shared.isIdleTimerDisabled = false
        web.stopLoading()
        web.load(URLRequest(url: URL(string: "about:blank")!))
        closed()
    }
    private func reload() {
        if web.url == nil { web.load(URLRequest(url: url)) } else { web.reload() }
    }
    private func close() { dismiss(animated: true) }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let scheme = action.request.url?.scheme?.lowercased() ?? ""
        return ["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        let alert = UIAlertController(title: "The game didn’t load", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Try again", style: .default) { [weak self] _ in self?.reload() })
        alert.addAction(UIAlertAction(title: "Close", style: .cancel) { [weak self] _ in self?.close() })
        if presentedViewController == nil { present(alert, animated: true) }
    }
    // Links that would open a new window stay in the game.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, cancel: false)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, cancel: true)
    }
    private func ask(_ message: String, cancel: Bool) async -> Bool {
        guard presentedViewController == nil else { return false }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            if cancel { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) }) }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
            present(alert, animated: true)
        }
    }
}
