import SwiftUI
import UIKit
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
        // Tall enough from the start: a view only paints what its frame covers, so a picture taller
        // than the initial frame would be captured with its bottom cut off.
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: renderWidth, height: 1600))
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = .clear

        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter

        // takeSnapshot only returns an image for a view that is actually in a window, so the web
        // view is hosted in an almost transparent one while it renders.
        let host = OffscreenWindowHost(width: renderWidth, height: 1600)
        host.attach(webView)

        // Loaded through an HTML wrapper that stretches the drawing to the viewport, so the capture
        // has no empty margin and the picture always fills the card.
        let html = """
        <html><head><meta name="viewport" content="width=\(Int(renderWidth))"></head>
        <body style="margin:0;background:transparent">
        <img src="\(url.absoluteString)" style="width:100%;display:block">
        </body></html>
        """
        // A real origin: with a nil base URL the picture is requested without a referer or the
        // session cookies, and hotlink protection then answers with an error page.
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.nodeseek.com"))
        let loaded = await waiter.wait()
        guard loaded else {
            host.detach()
            return nil
        }

        // The wrapper makes the picture exactly as wide as the viewport, so only the height varies.
        // Measured only once the picture has decoded: a half-loaded image reports a short height
        // and the capture would clip its bottom.
        let art = await webView.artboardSize(fallback: CGSize(width: renderWidth, height: renderWidth))
        host.resize(to: art)
        webView.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(120))

        // A PDF capture draws the whole document; a screenshot only captures what the hosting
        // window can show, which is why anything taller than the screen lost its bottom edge.
        let pdfConfiguration = WKPDFConfiguration()
        pdfConfiguration.rect = CGRect(origin: .zero, size: art)
        let pdf: Data? = await withCheckedContinuation { continuation in
            webView.createPDF(configuration: pdfConfiguration) { result in
                continuation.resume(returning: try? result.get())
            }
        }
        host.detach()

        guard let pdf, let image = Self.rasterise(pdf, width: renderWidth) else { return nil }
        cache[key] = image
        return image
    }
}

/// A barely visible container in the key window: `takeSnapshot` only renders views that are
/// actually on screen, and a detached `UIWindow` does not count.
@MainActor
private final class OffscreenWindowHost {
    private let container = UIView()

    init(width: CGFloat, height: CGFloat) {
        container.frame = CGRect(x: 0, y: 0, width: width, height: height)
        container.alpha = 0.01
        container.isUserInteractionEnabled = false
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
           let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first {
            window.addSubview(container)
        }
    }

    func attach(_ view: UIView) {
        container.addSubview(view)
        view.frame = container.bounds
    }

    func resize(to size: CGSize) {
        container.frame = CGRect(origin: .zero, size: size)
        container.subviews.first?.frame = CGRect(origin: .zero, size: size)
    }

    func detach() {
        container.removeFromSuperview()
    }
}

private extension SVGImageRenderer {
    /// Turns the first PDF page into a bitmap at the requested width.
    static func rasterise(_ data: Data, width: CGFloat) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData),
              let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let scale = width / box.width
        let size = CGSize(width: width, height: box.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { context in
            let cg = context.cgContext
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: scale, y: -scale)
            cg.drawPDFPage(page)
        }
        return image.cgImage
    }
}

private final class LoadWaiter: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var result: Bool?

    func wait() async -> Bool {
        // The load can finish before this is called; answer from the stored result then.
        if let result { return result }
        return await withCheckedContinuation { continuation in
            if let result {
                continuation.resume(returning: result)
                return
            }
            self.continuation = continuation
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                self.finish(false)
            }
        }
    }

    private func finish(_ value: Bool) {
        guard result == nil else { return }
        result = value
        continuation?.resume(returning: value)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // One more turn lets the SVG finish painting.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            self.finish(true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(false)
    }
}

private extension WKWebView {
    /// The size of the picture itself, measured once it has actually decoded.
    func artboardSize(fallback: CGSize) async -> CGSize {
        let script = """
        (() => {
          const img = document.images[0];
          if (!img || !img.complete || img.naturalWidth === 0) return "";
          const w = document.documentElement.clientWidth;
          const box = img.getBoundingClientRect();
          // The picture's own box only: the body fills the viewport, so its scroll height says
          // nothing about how tall the picture is and would pad the capture with empty space.
          const h = Math.max(box.height, box.bottom);
          return JSON.stringify({ w: w, h: h });
        })()
        """
        for _ in 0..<30 {
            if let raw = try? await evaluateJavaScript(script) as? String, !raw.isEmpty,
               let data = raw.data(using: .utf8),
               let size = try? JSONDecoder().decode(Artboard.self, from: data),
               size.w > 20, size.h > 20 {
                return CGSize(width: size.w, height: size.h)
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return fallback
    }

    private struct Artboard: Decodable {
        let w: Double
        let h: Double
    }
}
