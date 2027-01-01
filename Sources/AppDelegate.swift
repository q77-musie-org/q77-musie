import UIKit
import AVFoundation
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool { true }
}

final class WebViewController: UIViewController, WKScriptMessageHandler {
    private var webView: WKWebView!
    private var chromeDark = false
    override var preferredStatusBarStyle: UIStatusBarStyle { chromeDark ? .lightContent : .darkContent }
    // Cloud page (GitHub Pages). Updating docs/index.html updates the app
    // instantly — no reinstall needed. Falls back to the bundled copy offline.
    private let remoteURL = URL(string: "https://q77-musie-org.github.io/q77-musie/")!

    override func viewDidLoad() {
        super.viewDidLoad()
        edgesForExtendedLayout = .all
        extendedLayoutIncludesOpaqueBars = true
        view.backgroundColor = UIColor(red: 0.949, green: 0.949, blue: 0.957, alpha: 1)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // Native fetch bridge: JS calls window.webkit.messageHandlers.nativeFetch
        // so platform APIs without CORS headers still work inside the shell.
        config.userContentController.add(self, name: "nativeFetch")
        // Official-login bridge (v3 / 1.0.2): JS calls
        // window.webkit.messageHandlers.nativeLogin with {id, url} and the
        // shell opens the platform's official login page in-app, then
        // returns the resulting MUSIC_U cookie to the page.
        config.userContentController.add(self, name: "nativeLogin")
        // Chrome bridge: player page asks for dark status-bar area.
        config.userContentController.add(self, name: "nativeChrome")
        config.userContentController.add(self, name: "nativeOpen")

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.isOpaque = true
        webView.backgroundColor = UIColor(red: 0.949, green: 0.949, blue: 0.957, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 0.949, green: 0.949, blue: 0.957, alpha: 1)
        webView.scrollView.contentInsetAdjustmentBehavior = .never; webView.scrollView.showsVerticalScrollIndicator = false
        webView.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(webView)

        let bust = URL(string: remoteURL.absoluteString + "?t=\(Int(Date().timeIntervalSince1970))") ?? remoteURL
        var req = URLRequest(url: bust, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 8
        webView.load(req)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification, object: nil)
    }
    @objc func routeChanged(){ pushBtName() }
    func pushBtName(){
        let outs = AVAudioSession.sharedInstance().currentRoute.outputs
        let bt = outs.first(where: { $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE })
        let name = bt?.portName ?? ""
        let esc = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        webView.evaluateJavaScript("window.__btName&&window.__btName('\(esc)')", completionHandler: nil)
    }

    // Full-bleed: the web view must extend under the status bar, otherwise
    // a native-coloured band and a hard divider line show at the top.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        layoutFullBleed()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let w = view.window { w.frame = UIScreen.main.bounds }
        layoutFullBleed(); pushBtName()
    }
    // Status-bar area transparent: extend the web view above the safe
    // area so the page itself shows under the clock/battery, no band.
    private func layoutFullBleed() {
        edgesForExtendedLayout = .all
        extendedLayoutIncludesOpaqueBars = true
        if let w = view.window { view.frame = w.bounds }
        webView?.frame = view.bounds
        // iOS 26/27 scroll-edge effect draws the hard divider under the
        // status bar; hide it so the bar is truly transparent.
        if #available(iOS 26.0, *) {
            webView?.scrollView.topEdgeEffect.isHidden = true
            webView?.scrollView.bottomEdgeEffect.isHidden = true
        }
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
        if message.name == "nativeOpen" {
            // Open externally (e.g. Gmail compose); fall back to web URL.
            let body = message.body as? [String: Any]
            if let u = (body?["url"] as? String).flatMap(URL.init(string:)) {
                UIApplication.shared.open(u, options: [:]) { ok in
                    if !ok, let f = (body?["fallback"] as? String).flatMap(URL.init(string:)) {
                        UIApplication.shared.open(f, options: [:], completionHandler: nil)
                    }
                }
            }
            return
        }
        if message.name == "nativeLogin" { handleNativeLogin(message); return }
        if message.name == "nativeChrome" {
            let dark = (message.body as? [String: Any])?["dark"] as? Bool ?? false
            chromeDark = dark
            let bg = UIColor(red: 0.949, green: 0.949, blue: 0.957, alpha: 1)
            view.backgroundColor = bg; view.window?.backgroundColor = bg
            webView.backgroundColor = bg; webView.scrollView.backgroundColor = bg
            setNeedsStatusBarAppearanceUpdate(); return
        }
        guard let body = message.body as? [String: Any],
              let urlStr = body["url"] as? String,
              let url = URL(string: urlStr),
              let id = body["id"] as? String else { return }
        let raw = (body["raw"] as? Bool) ?? false
        var req = URLRequest(url: url)
        req.httpMethod = (body["method"] as? String) ?? "GET"
        req.timeoutInterval = 15
        if let headers = body["headers"] as? [String: String] {
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        }
        if let b = body["body"] as? String, !b.isEmpty { req.httpBody = b.data(using: .utf8) }
        let session: URLSession
        if (body["noRedirect"] as? Bool) == true {
            session = URLSession(configuration: .default, delegate: redirectBlocker, delegateQueue: nil)
        } else {
            session = URLSession.shared
        }
        session.dataTask(with: req) { [weak self] data, resp, err in
            if let err = err {
                self?.reply(id: id, ok: false, text: err.localizedDescription); return
            }
            let bodyText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if !raw {
                self?.reply(id: id, ok: true, text: bodyText); return
            }
            let http = resp as? HTTPURLResponse
            var headers: [String: String] = [:]
            if let http = http {
                for (k, v) in http.allHeaderFields {
                    headers[String(describing: k).lowercased()] = String(describing: v)
                }
            }
            let envelope: [String: Any] = [
                "__nativeRaw": true,
                "status": http?.statusCode ?? 0,
                "headers": headers,
                "body": bodyText,
                "bodyBase64": data?.base64EncodedString() ?? "",
            ]
            let json = (try? JSONSerialization.data(withJSONObject: envelope))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            self?.reply(id: id, ok: true, text: json)
        }.resume()
    }

    // MARK: - nativeLogin bridge (v3 / 1.0.2) — official NetEase login page
    // JS: {id, url: "https://music.163.com/#/login"}
    // Reply ok: JSON {cookie, musicU}; reply !ok: "cancelled" / reason.
    // Only music.163.com is ever opened, and only its cookies are returned.
    private var loginController: OfficialLoginViewController?

    private func handleNativeLogin(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let id = body["id"] as? String else { return }
        let urlStr = (body["url"] as? String) ?? "https://music.163.com/#/login"
        guard let url = URL(string: urlStr), url.host == "music.163.com" else {
            reply(id: id, ok: false, text: "unsupported login url"); return
        }
        guard loginController == nil else {
            reply(id: id, ok: false, text: "login already open"); return
        }
        // Drop any stale NetEase login cookies first, so a MUSIC_U seen while
        // the official page is open really comes from this login (and account
        // switching works).
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { [weak self] cookies in
            let stale = cookies.filter {
                $0.domain.contains("163.com") && ["MUSIC_U", "__csrf"].contains($0.name)
            }
            let group = DispatchGroup()
            for cookie in stale {
                group.enter(); store.delete(cookie) { group.leave() }
            }
            group.notify(queue: .main) {
                guard let self = self else { return }
                let vc = OfficialLoginViewController(url: url) { [weak self] result in
                    self?.loginController = nil
                    switch result {
                    case .success(let payload): self?.reply(id: id, ok: true, text: payload)
                    case .failure(let reason): self?.reply(id: id, ok: false, text: reason)
                    }
                }
                vc.modalPresentationStyle = .fullScreen
                self.loginController = vc
                self.present(vc, animated: true)
            }
        }
    }

    private func reply(id: String, ok: Bool, text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let data = try? JSONSerialization.data(withJSONObject: [text]),
                  let json = String(data: data, encoding: .utf8) else { return }
            self.webView.evaluateJavaScript(
                "window[\(id.debugDescription)] && window[\(id.debugDescription)](\(ok), \(json)[0])",
                completionHandler: nil)
        }
    }
}

// Full-screen official NetEase login page. Polls the shared cookie store for
// MUSIC_U; as soon as the official page sets it, the login is done and the
// 163.com cookies are handed back to the cloud page. The user can also tap
// 完成 to check manually, or 取消 to abort.
final class OfficialLoginViewController: UIViewController, WKNavigationDelegate {
    enum LoginResult {
        case success(String)
        case failure(String)
    }

    private let url: URL
    private let completion: (LoginResult) -> Void
    private var webView: WKWebView!
    private var timer: Timer?
    private var finished = false

    init(url: URL, completion: @escaping (LoginResult) -> Void) {
        self.url = url
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white

        let bar = UIView()
        bar.backgroundColor = .white
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        let cancel = UIButton(type: .system)
        cancel.setTitle("取消", for: .normal)
        cancel.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        let done = UIButton(type: .system)
        done.setTitle("完成", for: .normal)
        done.titleLabel?.font = .boldSystemFont(ofSize: 17)
        done.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        let title = UILabel()
        title.text = "网易云官方登录"
        title.font = .boldSystemFont(ofSize: 16)
        title.textAlignment = .center
        for sub in [cancel, title, done] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(sub)
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // 2027-01-01 user: login page shows ONLY the QR code.
        // Hide the desktop site chrome around the official QR card and
        // centre/enlarge the code; re-apply on an interval because the
        // page re-renders when the QR refreshes.
        let qrOnlyJS = #"""
        (function(){
          function findQR(){
            var els=[].slice.call(document.querySelectorAll('img,canvas'));
            var qr=null,best=0;
            els.forEach(function(el){
              var r=el.getBoundingClientRect();
              if(r.width>90&&r.height>90&&Math.abs(r.width-r.height)<r.width*0.25&&r.width>best){
                best=r.width;qr=el}});
            return qr}
          function apply(){
            try{
              if(window===window.top){
                var f=document.querySelector('iframe');
                if(f){f.style.cssText='position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;border:0!important;z-index:2147483646!important;background:#fff!important';
                  document.body.style.background='#fff';document.body.style.overflow='hidden'}
                return}
              var qr=findQR();if(!qr)return;
              var src='';
              if(qr.tagName==='IMG')src=qr.currentSrc||qr.src;
              else{try{src=qr.toDataURL()}catch(e){}}
              if(!src)return;
              var ov=document.getElementById('__qrOnly');
              if(!ov){
                ov=document.createElement('div');ov.id='__qrOnly';
                ov.style.cssText='position:fixed;inset:0;background:#fff;z-index:2147483647;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:22px';
                ov.innerHTML='<div style="font:600 20px -apple-system,sans-serif;color:#111">网易云扫码登录</div><img id="__qrImg" style="width:72vw;height:72vw;image-rendering:pixelated"><div style="font:14px -apple-system,sans-serif;color:#888">打开网易云音乐 App 扫一扫</div>';
                document.body.appendChild(ov)}
              var img=document.getElementById('__qrImg');
              if(img&&img.src!==src)img.src=src;
            }catch(e){}
          }
          apply();setInterval(apply,700);
        })();
        """#
        config.userContentController.addUserScript(
            WKUserScript(source: qrOnlyJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        // Desktop UA so music.163.com serves its official login page
        // (QR / phone / account login) instead of bouncing to the app.
        webView.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 48),
            cancel.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 16),
            cancel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            done.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -16),
            done.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            title.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            title.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            webView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        webView.load(URLRequest(url: url))
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.checkCookies(manual: false)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        checkCookies(manual: false)
    }

    @objc private func cancelTapped() { finish(.failure("cancelled")) }
    @objc private func doneTapped() { checkCookies(manual: true) }

    private func checkCookies(manual: Bool) {
        guard !finished else { return }
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self, !self.finished else { return }
            let mine = cookies.filter { $0.domain.contains("163.com") }
            guard let musicU = mine.first(where: { $0.name == "MUSIC_U" && !$0.value.isEmpty }) else {
                if manual {
                    let alert = UIAlertController(
                        title: "还没登录完成",
                        message: "请先在官方页面完成登录，再点完成。",
                        preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好", style: .default))
                    self.present(alert, animated: true)
                }
                return
            }
            // Keep the cookies the cloud page needs for NetEase API calls.
            let keep = ["MUSIC_U", "__csrf", "NMTID", "MUSIC_A", "__remember_me"]
            var parts: [String] = []
            for name in keep {
                if let c = mine.first(where: { $0.name == name && !$0.value.isEmpty }) {
                    parts.append("\(c.name)=\(c.value)")
                }
            }
            let payload: [String: String] = [
                "cookie": parts.joined(separator: "; "),
                "musicU": musicU.value,
            ]
            let json = (try? JSONSerialization.data(withJSONObject: payload))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            self.finish(.success(json))
        }
    }

    private func finish(_ result: LoginResult) {
        guard !finished else { return }
        finished = true
        timer?.invalidate(); timer = nil
        dismiss(animated: true) { [completion] in completion(result) }
    }
}
