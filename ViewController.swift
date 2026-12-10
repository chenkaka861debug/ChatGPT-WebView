import UIKit
import WebKit

final class ViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private static let homeURL = URL(string: "https://chatgpt.com/")!
    private static let loginURL = URL(string: "https://chatgpt.com/auth/login")!
    private static let inAppHosts: Set<String> = [
        "chatgpt.com", "chat.openai.com", "auth.openai.com", "auth0.openai.com",
        "challenges.cloudflare.com", "setup.workos.com", "appleid.apple.com",
        "account.apple.com", "login.live.com", "login.microsoftonline.com"
    ]

    private let webContainer = UIView()
    private let activityIndicator = UIActivityIndicatorView(style: .large)
    private var mainWebView: WKWebView!
    private var popups: [WKWebView] = []
    private var closeButton: UIBarButtonItem!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        closeButton = UIBarButtonItem(title: "Close window", style: .plain,
                                      target: self, action: #selector(closeTopWindow))
        let toolbar = UIToolbar()
        toolbar.items = [
            UIBarButtonItem(title: "Sign in", style: .plain, target: self, action: #selector(signIn)),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            closeButton,
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(title: "Browser", style: .plain, target: self, action: #selector(openBrowserLogin))
        ]
        closeButton.isHidden = true
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        webContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)
        view.addSubview(webContainer)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webContainer.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            webContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(WKUserScript(source: """
            if (!document.querySelector('meta[name="viewport"]')) {
                const meta = document.createElement('meta');
                meta.name = 'viewport';
                meta.content = 'width=device-width, initial-scale=1.0';
                document.head.appendChild(meta);
            }
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        mainWebView = makeWebView(configuration: config)
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        activityIndicator.hidesWhenStopped = true
        webContainer.addSubview(activityIndicator)
        NSLayoutConstraint.activate([
            activityIndicator.centerXAnchor.constraint(equalTo: webContainer.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: webContainer.centerYAnchor)
        ])
        mainWebView.load(URLRequest(url: Self.homeURL))
    }

    private func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        let webView = WKWebView(frame: webContainer.bounds, configuration: configuration)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.backgroundColor = .systemBackground
        webView.isOpaque = false
        webContainer.addSubview(webView)
        return webView
    }

    @objc private func signIn() {
        while let popup = popups.last {
            closeWindow(popup)
        }
        mainWebView.load(URLRequest(url: Self.loginURL))
    }

    @objc private func openBrowserLogin() {
        UIApplication.shared.open(Self.loginURL)
    }

    @objc private func closeTopWindow() {
        if let popup = popups.last { closeWindow(popup) }
    }

    private func closeWindow(_ webView: WKWebView) {
        popups.removeAll { $0 === webView }
        webView.stopLoading()
        webView.removeFromSuperview()
        closeButton.isHidden = popups.isEmpty
    }

    private static func isInAppHost(_ host: String) -> Bool {
        inAppHosts.contains(host) || host.hasSuffix(".chatgpt.com") || host.hasSuffix(".auth.openai.com")
    }

    private func showBrowserFallback(title: String, message: String) {
        guard viewIfLoaded?.window != nil, presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Open browser", style: .default) { [weak self] _ in
            self?.openBrowserLogin()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func allowTopLevelNavigation(_ action: WKNavigationAction) -> Bool {
        guard let url = action.request.url else { return false }
        if url.absoluteString == "about:blank" { return true }
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        if Self.isInAppHost(host) { return true }

        if host == "accounts.google.com" {
            showBrowserFallback(title: "Google sign-in",
                                message: "Google requires a browser for this sign-in. The browser keeps its own ChatGPT session.")
        } else if action.navigationType == .linkActivated {
            UIApplication.shared.open(url)
        } else {
            showBrowserFallback(title: "Page redirected",
                                message: "This page tried to open \(host). If you were signing in, you can restart sign-in in your browser.")
        }
        return false
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // WebKit asks createWebViewWith to handle navigations with no target frame.
        guard action.targetFrame?.isMainFrame == true else {
            decisionHandler(.allow)
            return
        }
        if action.request.url?.scheme == "blob", Self.isInAppHost(action.sourceFrame.securityOrigin.host) {
            decisionHandler(.allow)
            return
        }
        decisionHandler(allowTopLevelNavigation(action) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard action.targetFrame == nil, allowTopLevelNavigation(action) else { return nil }
        // Use WebKit's supplied configuration to preserve the opener and its session.
        let popup = makeWebView(configuration: configuration)
        popups.append(popup)
        closeButton.isHidden = false
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if popups.contains(where: { $0 === webView }) { closeWindow(webView) }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView === mainWebView { activityIndicator.startAnimating() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === mainWebView { activityIndicator.stopAnimating() }
    }

    private func reportLoadFailure(in webView: WKWebView, error: Error) {
        if webView === mainWebView { activityIndicator.stopAnimating() }
        guard webView === (popups.last ?? mainWebView) else { return }
        let loadError = error as NSError
        if loadError.domain == NSURLErrorDomain && loadError.code == NSURLErrorCancelled { return }
        showBrowserFallback(title: "Page did not load",
                            message: "Check your connection, then tap Sign in to try again or open ChatGPT in your browser.")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        reportLoadFailure(in: webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        reportLoadFailure(in: webView, error: error)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard presentedViewController == nil else {
            completionHandler()
            return
        }
        let alert = UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }
}
