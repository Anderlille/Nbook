import NodeSeekClient
import NodeSeekCore
import SwiftUI

struct InboxList<Item: Identifiable, LeadingContent: View, Row: View>: View {
    let items: [Item]?
    let emptyTitle: String
    let emptySymbol: ImageResource
    let error: LoadFailure?
    let isBusy: Bool
    let reload: () async -> Void
    let isSelected: Bool
    let leadingContent: LeadingContent
    @ViewBuilder let row: (Item) -> Row
    @Environment(AccountSession.self) private var account
    @State private var showsVerification = false

    var body: some View {
        List {
            leadingContent
            if let items, !items.isEmpty {
                if let error {
                    // Keep what's already listed and note the failure above it.
                    Section {
                        LoadFailureBanner(failure: error, isRetrying: isBusy) { Task { await reload() } }
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                ForEach(items, content: row)
                    .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(.seekHairline)
            } else {
                // Keep the list scrollable when neither a search field nor inbox rows are visible.
                Color.clear
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityHidden(true)
            }
        }
        .listStyle(.plain)
        .accessibilityHidden(!isSelected)
        .scrollContentBackground(.hidden)
        .readableContentMargins()
        // Same as the feed: no bounce, so nothing moves and nothing can jump.
        // The list's first row is the search field, so the indicator sits below it, level with the
        // first row of content rather than inside the field.
        // The search field is the list's first row; the indicator centres on the first row below it,
        // which is the same place the pinned bar occupies on the feed.
        .fixedTopRefresh(topPadding: 48) { await reload() }
        .background {
            if isSelected {
                Color.clear.menuRefreshable { await reload() }
            }
        }
        .overlay {
            if items?.isEmpty != false {
                // Kept clear of the top strip so the refresh spinner is not covered by the empty
                // state, and left in place while refreshing so the list does not jump.
                Group {
                    if let error {
                        LoadFailureView(failure: error, isRetrying: isBusy,
                                        offersWebsite: account.website.needsWebsite || account.signInStatus == .signedOut,
                                        retry: { Task { await reload() } }, verify: { showsVerification = true })
                    } else if items == nil {
                        // Only the first load shows a spinner here; a refresh must not swap the
                        // empty state out and back, which read as a two-frame jump.
                        ProgressView().accessibilityLabel("正在加载")
                    } else {
                        ContentUnavailableView(emptyTitle, image: emptySymbol)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.top, 64)
            }
        }
        .sheet(isPresented: $showsVerification, onDismiss: { Task { await reload() } }) {
            WebsiteView(initialURL: NodeSeekRoute.home.url)
        }
    }
}
