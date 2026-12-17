import SwiftUI
import WebKit

/// Plays the exported vector layers and Figma keyframes locally. WebKit is only the
/// transparent artwork renderer; screen layout, controls and navigation stay native.
struct AnimatedIllustration: UIViewRepresentable {
    let resource: String
    let fallbackName: String
    var isActive = true

    func makeUIView(context: Context) -> IllustrationPlayer {
        IllustrationPlayer(resource: resource, fallbackName: fallbackName)
    }

    func updateUIView(_ uiView: IllustrationPlayer, context: Context) {
        uiView.setActive(isActive)
    }

    static func dismantleUIView(_ uiView: IllustrationPlayer, coordinator: ()) {
        uiView.stop()
    }
}

final class IllustrationPlayer: UIView, WKNavigationDelegate {
    private let fallback: UIImageView
    private let webView: WKWebView
    private let resourceDirectory: URL?
    private var stopped = false
    private var requestedActive = true
    private var ready = false

    init(resource: String, fallbackName: String) {
        let directory = Bundle.main.resourceURL?
            .appendingPathComponent("IllustrationMotion", isDirectory: true)
            .appendingPathComponent(resource, isDirectory: true)
        let poster = directory.flatMap { UIImage(contentsOfFile: $0.appendingPathComponent("poster.png").path) }
        fallback = UIImageView(image: poster ?? UIImage(named: fallbackName))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        resourceDirectory = directory
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        fallback.contentMode = .scaleAspectFit
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        webView.isHidden = true
        webView.navigationDelegate = self
        for child in [fallback, webView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            addSubview(child)
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: leadingAnchor),
                child.trailingAnchor.constraint(equalTo: trailingAnchor),
                child.topAnchor.constraint(equalTo: topAnchor),
                child.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
        }
        if let resourceDirectory {
            let page = resourceDirectory.appendingPathComponent("index.html")
            if FileManager.default.fileExists(atPath: page.path) {
                webView.loadFileURL(page, allowingReadAccessTo: resourceDirectory)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updatePlayback()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("Array.from(document.images).every(image => image.complete && image.naturalWidth > 0)") { [weak self] result, error in
            guard let self, !self.stopped, error == nil, result as? Bool == true else { return }
            self.webView.alpha = 0
            self.webView.isHidden = false
            // Reveal the same first frame as the poster before starting the timeline.
            self.webView.evaluateJavaScript("fit(); document.getAnimations().forEach(a => a.currentTime = 0)") { [weak self] _, _ in
                guard let self, !self.stopped else { return }
                UIView.animate(withDuration: 0.15, animations: {
                    self.webView.alpha = 1
                }, completion: { _ in
                    guard !self.stopped else { return }
                    self.fallback.isHidden = true
                    self.ready = true
                    self.updatePlayback()
                })
            }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        fallback.isHidden = false
        webView.isHidden = true
        ready = false
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // No remote content, links or navigation can leave this bundled illustration.
        let allowed = navigationAction.request.url.map { url in
            url.isFileURL && url.standardizedFileURL.deletingLastPathComponent() == resourceDirectory?.standardizedFileURL
        } ?? false
        decisionHandler(allowed ? .allow : .cancel)
    }

    func stop() {
        stopped = true
        webView.evaluateJavaScript("window.setMotionActive?.(false)", completionHandler: nil)
        webView.stopLoading()
        webView.navigationDelegate = nil
    }

    func setActive(_ active: Bool) {
        guard requestedActive != active else { return }
        requestedActive = active
        updatePlayback()
    }

    private func updatePlayback() {
        let active = window != nil && requestedActive && ready && !stopped
        webView.evaluateJavaScript("window.setMotionActive?.(\(active ? "true" : "false"))", completionHandler: nil)
    }
}
