import NodeSeekClient
import SwiftUI
import UIKit
import WebKit

struct InAppBrowserRequest: Identifiable {
    let id = UUID()
    let url: URL
}

/// Every web link opens in the app's own browser instead of handing the reader to Safari.
@MainActor
@Observable
final class InAppBrowserRouter {
    static let shared = InAppBrowserRouter()
    private(set) var request: InAppBrowserRequest?

    func open(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            UIApplication.shared.open(url)
            return
        }
        request = InAppBrowserRequest(url: url)
    }

    func close() { request = nil }
}

/// A plain browser with a way out.
///
/// NodeSeek's own sites open in the app's session, so they stay signed in. Every other link gets a
/// throwaway session: its own cookie jar, nothing written to disk, cleared when the sheet closes.
struct InAppBrowser: View {
    let url: URL
    @State private var page: WebPage
    @Environment(\.dismiss) private var dismiss

    init(url: URL) {
        self.url = url
        _page = State(initialValue: SitePage.make(persistent: url.belongsToNodeSeek))
    }

    var body: some View {
        NavigationStack {
            WebView(page)
                .background(Color.seekCanvas)
                .overlay(alignment: .top) {
                    if page.isLoading { ProgressView(value: page.estimatedProgress).tint(.seekGreen) }
                }
                .navigationTitle(page.url?.host() ?? url.host() ?? "网页")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("用 Safari 打开", image: .inkOpenExternal) {
                            UIApplication.shared.open(page.url ?? url)
                        }
                        .accessibilityLabel("用 Safari 打开")
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button("后退", image: .inkBack) { page.goBack() }
                            .disabled(!page.canGoBack)
                            .accessibilityLabel("后退")
                        Spacer()
                        Button("前进", image: .inkNext) { page.goForward() }
                            .disabled(!page.canGoForward)
                            .accessibilityLabel("前进")
                        Spacer()
                        Button("重新加载", image: .inkReloadPage) { page.reload() }
                            .accessibilityLabel("重新加载")
                    }
                }
                .task { page.load(url) }
        }
        .onDisappear {
            // Nothing survives a throwaway visit, so the next link starts from a clean slate.
            guard !url.belongsToNodeSeek else { return }
            Task { await SitePage.clearThrowawayStore() }
        }
    }
}

extension URL {
    /// The sites that should keep the reader signed in, rather than open in a throwaway session.
    var belongsToNodeSeek: Bool {
        guard let host = host()?.lowercased() else { return false }
        return ["nodeseek.com", "seek.li"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
