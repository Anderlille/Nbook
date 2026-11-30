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

/// A plain browser with a way out. It keeps a throwaway session: its own cookie jar, nothing
/// written to disk, and nothing shared with the app's site session or any other browser.
struct InAppBrowser: View {
    let url: URL
    @State private var page = SitePage.make(persistent: false)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebView(page)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .overlay(alignment: .top) {
                    if page.isLoading { ProgressView(value: page.estimatedProgress).tint(.seekGreen) }
                }
                .navigationTitle(page.url?.host() ?? url.host() ?? "网页")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("重新加载", image: .inkReloadPage) { page.reload() }
                    }
                }
                .task { page.load(url) }
        }
        .onDisappear {
            // Nothing survives the visit, so the next link starts from a clean slate.
            WKWebsiteDataStore.nonPersistent().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                          modifiedSince: .distantPast) { }
        }
    }
}
