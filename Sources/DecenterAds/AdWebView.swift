import UIKit
import WebKit

@MainActor
protocol AdWebViewDelegate: AnyObject {
    func adWebViewDidFinish(_ view: AdWebView)
    func adWebViewDidFail(_ view: AdWebView)
    func adWebViewDidClick(_ view: AdWebView)
    func adWebViewRequestsClose(_ view: AdWebView)
    func adWebViewRequestsExpand(_ view: AdWebView)
}

/// WKUserContentController retains its handler: this breaks the cycle with AdWebView.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: AdWebView?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let target = self.target
        let isMainFrame = message.frameInfo.isMainFrame
        let body = message.body as? [String: Any]
        Task { @MainActor in
            guard isMainFrame, let cmd = body?["cmd"] as? String else { return }
            target?.handle(cmd: cmd, url: body?["url"] as? String)
        }
    }
}

/// Renders one creative: HTML in a WKWebView, the MRAID bridge, the rules for what a creative may do.
/// A creative cannot leave its slot or open anything unless the user has just tapped it.
@MainActor
final class AdWebView: UIView {
    private static let renderTimeout: TimeInterval = 10
    private static let tapWindow: TimeInterval = 1

    weak var delegate: AdWebViewDelegate?
    /// Fired once per ad on the first click.
    var clickTrackers: [String]?
    /// Signed install from the bid, opens the StoreKit sheet on click.
    var skadn: SKAdParameters?

    private let webView: WKWebView
    private let handler = WeakScriptHandler()
    private var lastTap = Date.distantPast
    private var viewable = false
    private var clickReported = false
    private var renderTimer: Timer?

    init(placementType: String, size: DecenterAdsBannerSize) {
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: MRAID.script(placementType: placementType),
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.add(handler, name: MRAID.handlerName)

        let config = WKWebViewConfiguration()
        config.userContentController = content
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: size.width, height: size.height), configuration: config)

        super.init(frame: webView.frame)
        handler.target = self

        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.frame = bounds
        addSubview(webView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(noteTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func load(_ ad: AdResponse.Ad) {
        clickReported = false
        viewable = false
        renderTimer?.invalidate()
        renderTimer = Timer.scheduledTimer(withTimeInterval: Self.renderTimeout, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.failRendering() }
        }
        // the server URL as base: relative creative URLs, such as mraid.js, resolve there
        webView.loadHTMLString(Self.page(for: ad), baseURL: DecenterAds.config?.serverURL)
    }

    /// Wraps fragments (e.g. `<script>` tags from a DSP) into a full page of the slot size.
    static func page(for ad: AdResponse.Ad) -> String {
        let html = ad.html ?? ""
        if html.range(of: "<html", options: .caseInsensitive) != nil {
            return html
        }
        return """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=\(ad.w),initial-scale=1,user-scalable=no">
        <style>html,body{margin:0;padding:0;width:\(ad.w)px;height:\(ad.h)px;overflow:hidden}</style>
        </head><body>\(html)</body></html>
        """
    }

    func setViewable(_ value: Bool) {
        guard value != viewable else { return }
        viewable = value
        evaluate("mraid._setViewable(\(value))")
    }

    func setMRAIDState(_ state: String) {
        pushGeometry()
        evaluate("mraid._setState('\(state)')")
    }

    private func pushGeometry() {
        let screen = window?.bounds.size ?? UIScreen.main.bounds.size
        let frame = window.map { convert(bounds, to: $0) } ?? bounds
        let info = """
        {position:{x:\(Int(frame.minX)),y:\(Int(frame.minY)),width:\(Int(frame.width)),height:\(Int(frame.height))},\
        maxSize:{width:\(Int(screen.width)),height:\(Int(screen.height))},\
        screenSize:{width:\(Int(screen.width)),height:\(Int(screen.height))}}
        """
        evaluate("mraid._update(\(info))")
    }

    private func evaluate(_ script: String) {
        webView.evaluateJavaScript("if(window.mraid){\(script)};void 0") { _, error in
            if let error = error {
                DecenterAds.log("mraid call failed: \(error.localizedDescription)")
            }
        }
    }

    @objc private func noteTap() {
        lastTap = Date()
    }

    private var hasRecentTap: Bool {
        Date().timeIntervalSince(lastTap) < Self.tapWindow
    }

    fileprivate func handle(cmd: String, url: String?) {
        switch cmd {
        case "open":
            if let url = url.flatMap(URL.init(string:)) {
                openIfTapped(url)
            }
        case "close":
            delegate?.adWebViewRequestsClose(self)
        case "expand":
            if hasRecentTap {
                delegate?.adWebViewRequestsExpand(self)
            }
        default:
            break
        }
    }

    private func openIfTapped(_ url: URL) {
        guard hasRecentTap, let scheme = url.scheme?.lowercased(),
              ["http", "https", "itms-apps", "itms-appss"].contains(scheme) else {
            DecenterAds.log("blocked open without a tap: \(url.absoluteString)")
            return
        }
        lastTap = .distantPast
        if !clickReported {
            clickReported = true
            AdClient.fire(clickTrackers, label: "click")
        }
        delegate?.adWebViewDidClick(self)
        AdClickRouter.open(url, skadn: skadn, from: self)
    }

    private func failRendering() {
        renderTimer?.invalidate()
        renderTimer = nil
        delegate?.adWebViewDidFail(self)
    }
}

extension AdWebView: UIGestureRecognizerDelegate {
    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

extension AdWebView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard renderTimer != nil else { return }
        renderTimer?.invalidate()
        renderTimer = nil
        DecenterAds.log("ad rendered")
        setMRAIDState("default")
        delegate?.adWebViewDidFinish(self)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failRendering()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failRendering()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failRendering()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        // a.click() from a script is also .linkActivated: only a real tap (noteTap) lets it through
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
            openIfTapped(url)
            decisionHandler(.cancel)
        } else if isMainFrame, navigationAction.navigationType == .other, renderTimer == nil {
            DecenterAds.log("blocked redirect: \(navigationAction.request.url?.absoluteString ?? "")")
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }
}

extension AdWebView: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            openIfTapped(url)
        }
        return nil
    }
}
