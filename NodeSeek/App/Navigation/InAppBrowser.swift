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
            browser
        }
        .onDisappear {
            // Nothing survives a throwaway visit, so the next link starts from a clean slate.
            guard !url.belongsToNodeSeek else { return }
            Task { await SitePage.clearThrowawayStore() }
        }
    }

    private var browser: some View {
        WebView(page)
            .background(Color.seekCanvas)
            .overlay(alignment: .top) { progress }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .task { page.load(url) }
    }

    @ViewBuilder
    private var progress: some View {
        if page.isLoading {
            ProgressView(value: page.estimatedProgress)
                .tint(.seekGreen)
        }
    }

    private var title: String {
        page.url?.host() ?? url.host() ?? "网页"
    }

    private var currentURL: URL {
        page.url ?? url
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("关闭") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                UIApplication.shared.open(currentURL)
            } label: {
                Label("用 Safari 打开", image: .inkOpenExternal)
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel("用 Safari 打开")
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button("后退", image: .inkBack) { page.goBack() }
                .disabled(!page.canGoBack)
            Button("前进", image: .inkNext) { page.goForward() }
                .disabled(!page.canGoForward)
            Button("重新加载", image: .inkReloadPage) { page.reload() }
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
