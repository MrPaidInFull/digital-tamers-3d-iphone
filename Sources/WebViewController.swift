import UIKit
import WebKit

/// Hosts the 3D game in a full-screen WKWebView served by LocalServer.
final class WebViewController: UIViewController, WKNavigationDelegate, UIScrollViewDelegate {
    private let server = LocalServer()
    private var webView: WKWebView!
    private let statusLabel = UILabel()
    private var pageLoaded = false

    private static let navy = UIColor(red: 4.0 / 255.0, green: 18.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = WebViewController.navy

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.alwaysBounceVertical = false
        wv.scrollView.alwaysBounceHorizontal = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.delegate = self
        wv.scrollView.showsVerticalScrollIndicator = false
        wv.scrollView.showsHorizontalScrollIndicator = false
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            wv.topAnchor.constraint(equalTo: view.topAnchor),
            wv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        webView = wv

        statusLabel.text = "Starting..."
        statusLabel.textColor = UIColor(white: 0.86, alpha: 1.0)
        statusLabel.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )

        // The completion handler runs on the main queue.
        server.start { [weak self] port in
            guard let self = self else { return }
            guard let port = port, let url = URL(string: "http://127.0.0.1:\(port)/index.html") else {
                self.showStatus("Could not start the game.\nClose the app and open it again.")
                return
            }
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            self.webView.load(request)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        server.stop()
    }

    // MARK: - Presentation

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { [.portrait, .landscapeLeft, .landscapeRight] }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { nil }

    @objc private func appDidEnterBackground() {
        // The page saves on visibilitychange and pagehide; this is a backup.
        webView?.evaluateJavaScript("window.dispatchEvent(new Event('pagehide'));", completionHandler: nil)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        if let host = url?.host, host == "127.0.0.1" || host == "localhost" {
            decisionHandler(.allow)
        } else if url?.scheme == "about" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        UIView.animate(withDuration: 0.25, animations: {
            self.statusLabel.alpha = 0
        }, completion: { _ in
            self.statusLabel.isHidden = true
        })
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showLoadError(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS can stop the web process while the app is in the background; reload.
        if let url = webView.url {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        }
    }

    private func showLoadError(_ error: Error) {
        if pageLoaded { return }
        // Ignore "cancelled" errors caused by our own policy decisions.
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        showStatus("The game could not load.\nClose the app and open it again.")
    }

    private func showStatus(_ text: String) {
        statusLabel.isHidden = false
        statusLabel.alpha = 1
        statusLabel.text = text
    }
}
