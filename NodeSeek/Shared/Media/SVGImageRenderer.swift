import SwiftUI
import WebKit

/// ImageIO cannot decode SVG, so the card images some profiles embed have to be drawn by WebKit
/// and snapshotted into a bitmap the rest of the image pipeline can use.
@MainActor
final class SVGImageRenderer {
    static let shared = SVGImageRenderer()

    private var cache: [String: CGImage] = [:]

    func image(for url: URL, width: CGFloat) async -> CGImage? {
        let key = "\(url.absoluteString)|\(Int(width))"
        if let cached = cache[key] { return cached }

        let renderWidth = max(320, min(width, 1200))
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: renderWidth, height: renderWidth))
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = .clear

        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter
        webView.load(URLRequest(url: url))
        guard await waiter.wait() else { return nil }

        // The document's own height decides the crop, so no blank band is captured.
        let height = await webView.contentHeight(fallback: renderWidth)
        webView.frame = CGRect(x: 0, y: 0, width: renderWidth, height: height)

        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: 0, y: 0, width: renderWidth, height: height)
        configuration.snapshotWidth = NSNumber(value: Double(renderWidth))
        guard let snapshot = try? await webView.takeSnapshot(configuration: configuration),
              let image = snapshot.cgImage else { return nil }

        cache[key] = image
        return image
    }
}

private final class LoadWaiter: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var finished = false

    func wait() async -> Bool {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                self.resume(false)
            }
        }
    }

    private func resume(_ value: Bool) {
        guard !finished else { return }
        finished = true
        continuation?.resume(returning: value)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // One more turn lets the SVG finish painting.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            self.resume(true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        resume(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        resume(false)
    }
}

private extension WKWebView {
    func contentHeight(fallback: CGFloat) async -> CGFloat {
        let value = try? await evaluateJavaScript(
            "Math.max(document.documentElement.scrollHeight, document.body.scrollHeight)"
        )
        guard let number = value as? NSNumber, number.doubleValue > 40 else { return fallback }
        return CGFloat(number.doubleValue)
    }
}
