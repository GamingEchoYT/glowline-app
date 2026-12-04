import SwiftUI
import WebKit

/// Where Glowline loads its screens from. Put your GitHub Pages address here,
/// for example "https://ajpellegrini.github.io/glowline-app/"  (keep the / at the end).
/// To update the app later, upload a new index.html to that GitHub repository:
/// every phone picks it up the next time Glowline is opened. No Xcode needed.
let glowlineUpdateURL = URL(string: "https://gamingechoyt.github.io/glowline-app/")!

/// Shows the Glowline app full screen and connects it to the iPhone's Bluetooth.
struct WebAppView: UIViewRepresentable {

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator

        let contentController = WKUserContentController()
        contentController.addUserScript(
            WKUserScript(source: BLEBridge.jsShim, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        contentController.add(coordinator.ble, name: "ble")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = coordinator
        coordinator.webView = webView
        coordinator.ble.webView = webView

        if glowlineUpdateURL.absoluteString.contains("YOUR-GITHUB-USERNAME") {
            coordinator.loadBundledFile()      // not set up yet: use the copy inside the app
        } else {
            coordinator.loadLatest()
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let ble = BLEBridge()
        weak var webView: WKWebView?
        private var usingFallback = false

        /// The newest version we've downloaded, kept for when there's no internet.
        private var savedCopy: URL {
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("glowline-latest.html")
        }

        /// Online: load straight from GitHub Pages (always the newest version).
        func loadLatest() {
            let request = URLRequest(url: glowlineUpdateURL,
                                     cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 6)
            webView?.load(request)
        }

        /// Offline or GitHub unreachable: use the last downloaded copy, else the one built into the app.
        /// Loaded with the GitHub address as its base so your saved colors, scenes and animations stay the same.
        func loadFallback() {
            guard !usingFallback, let webView = webView else { return }
            usingFallback = true
            let html = (try? String(contentsOf: savedCopy, encoding: .utf8)) ?? bundledHTML()
            webView.loadHTMLString(html, baseURL: glowlineUpdateURL)
        }

        func loadBundledFile() {
            if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
                webView?.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                webView?.loadHTMLString(bundledHTML(), baseURL: nil)
            }
        }

        private func bundledHTML() -> String {
            if let url = Bundle.main.url(forResource: "index", withExtension: "html"),
               let html = try? String(contentsOf: url, encoding: .utf8) { return html }
            return "<body style='background:#000;color:#fff;font:17px -apple-system;padding:40px'>Couldn't load Glowline. Connect to the internet and open the app again.</body>"
        }

        /// After a successful online load, save a copy for offline use.
        private func saveLatestCopy() {
            let request = URLRequest(url: glowlineUpdateURL,
                                     cachePolicy: .reloadIgnoringLocalCacheData,
                                     timeoutInterval: 10)
            URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
                guard let self = self,
                      let data = data,
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      let html = String(data: data, encoding: .utf8),
                      html.contains("Glowline") else { return }
                try? html.write(to: self.savedCopy, atomically: true, encoding: .utf8)
            }.resume()
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            // GitHub page missing or broken (404 etc.): fall back instead of showing an error page.
            if navigationResponse.isForMainFrame,
               let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 400 {
                decisionHandler(.cancel)
                loadFallback()
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            loadFallback()      // no internet, timeout, etc.
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if !usingFallback, webView.url?.host == glowlineUpdateURL.host { saveLatestCopy() }
        }

        /// Only your Glowline site opens inside the app. Other links open in Safari.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            if url.isFileURL || url.scheme == "about" || url.host == glowlineUpdateURL.host {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.cancel)
        }
    }
}
