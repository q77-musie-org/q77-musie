import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds); window.backgroundColor = .white
        window.rootViewController = WebViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

final class WebViewController: UIViewController, WKScriptMessageHandler {
    private var webView: WKWebView!
    // Cloud page (GitHub Pages). Updating docs/index.html updates the app
    // instantly — no reinstall needed. Falls back to the bundled copy offline.
    private let remoteURL = URL(string: "https://q77-musie-org.github.io/q77-musie/")!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // Native fetch bridge: JS calls window.webkit.messageHandlers.nativeFetch
        // so platform APIs without CORS headers still work inside the shell.
        config.userContentController.add(self, name: "nativeFetch")

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.isOpaque = true
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white
        webView.scrollView.contentInsetAdjustmentBehavior = .never; webView.scrollView.showsVerticalScrollIndicator = false
        webView.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        view.addSubview(webView); NSLayoutConstraint.activate([webView.topAnchor.constraint(equalTo: view.topAnchor), webView.leadingAnchor.constraint(equalTo: view.leadingAnchor), webView.trailingAnchor.constraint(equalTo: view.trailingAnchor), webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)])

        var req = URLRequest(url: remoteURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        webView.load(req)
    }

    // MARK: - nativeFetch bridge (v2)
    // JS: {url, id, method?, headers?, body?, raw?, noRedirect?}
    // Default reply: response body text (v1 compatible).
    // raw reply: JSON envelope {__nativeRaw, status, headers, body, bodyBase64}
    // so JS can read Set-Cookie (QQ QR login) and binary bodies (QR PNG).
    // Credentials are only ever sent to the platform domain JS asked for.
    private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
    private let redirectBlocker = RedirectBlocker()

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let urlStr = body["url"] as? String,
              let cb = body["id"] as? String,
              let url = URL(string: urlStr) else { return }

        var req = URLRequest(url: url)
        req.timeoutInterval = 14
        req.httpMethod = (body["method"] as? String) ?? "GET"
        if let headers = body["headers"] as? [String: String] {
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        }
        if req.value(forHTTPHeaderField: "Referer") == nil {
            req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        }
        if let payload = body["body"] as? String, !payload.isEmpty {
            req.httpBody = payload.data(using: .utf8)
        }
        let raw = (body["raw"] as? Bool) ?? false
        let noRedirect = (body["noRedirect"] as? Bool) ?? false
        let session = noRedirect
            ? URLSession(configuration: .default, delegate: redirectBlocker, delegateQueue: nil)
            : URLSession.shared
        session.dataTask(with: req) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                func reply(_ ok: Bool, _ text: String) {
                    if let json = try? JSONSerialization.data(withJSONObject: [text]),
                       let quoted = String(data: json, encoding: .utf8) {
                        let literal = String(quoted.dropFirst().dropLast())
                        self.webView.evaluateJavaScript(
                            "window.\(cb)&&window.\(cb)(\(ok),\(literal))")
                    }
                }
                guard let data, error == nil else { reply(false, "fetch failed"); return }
                if raw {
                    var headers: [String: String] = [:]
                    var status = 0
                    if let http = response as? HTTPURLResponse {
                        status = http.statusCode
                        for (k, v) in http.allHeaderFields {
                            headers[String(describing: k).lowercased()] = String(describing: v)
                        }
                    }
                    let envelope: [String: Any] = [
                        "__nativeRaw": true,
                        "status": status,
                        "headers": headers,
                        "body": String(data: data, encoding: .utf8) ?? "",
                        "bodyBase64": data.base64EncodedString(),
                    ]
                    if let json = try? JSONSerialization.data(withJSONObject: envelope),
                       let text = String(data: json, encoding: .utf8) {
                        reply(true, text)
                    } else { reply(false, "fetch failed") }
                } else if let text = String(data: data, encoding: .utf8) {
                    reply(true, text)
                } else { reply(false, "fetch failed") }
            }
        }.resume()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .darkContent }
}
