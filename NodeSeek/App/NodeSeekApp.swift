import NodeSeekClient
import SwiftUI

@main
struct NodeSeekApp: App {
    @State private var account = makeAccount()
    @State private var pageRefresh = PageRefreshController()
    @State private var macToolbar = MacToolbarModel()
    @State private var browser = InAppBrowserRouter.shared
    @State private var signInReward: Int?
    @Environment(\.scenePhase) private var scenePhase
    @State private var backgroundedAt: Date?
    @AppStorage("appearance") private var appearance = AppAppearance.system
    #if targetEnvironment(macCatalyst)
    @State private var updater = MacUpdater()
    #endif

    private static func makeAccount() -> AccountSession {
        #if DEBUG
        if let fixture = ProcessInfo.processInfo.environment["NODESEEK_UI_TEST_WEBSITE"] {
            do { return try AccountSession.fixtureForUITests(fixture) }
            catch { preconditionFailure("Invalid UI test website fixture: \(error)") }
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-offline") {
            return AccountSession.offlineForUITests()
        }
        #endif
        return AccountSession()
    }

    /// Signs in for the day when the reader asked for it, then says what it paid.
    private func runAutoSignIn() async {
        guard let gain = await account.autoSignInIfNeeded() else { return }
        withAnimation(.snappy(duration: 0.28)) { signInReward = gain }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .overlay(alignment: .top) {
                    if let signInReward {
                        SignInRewardToast(gain: signInReward)
                            .padding(.top, 6)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .task(id: signInReward) {
                                try? await Task.sleep(for: .seconds(3))
                                withAnimation(.snappy(duration: 0.28)) { self.signInReward = nil }
                            }
                    }
                }
                .modifier(UITestDynamicTypeModifier())
                .environment(account)
                .environment(\.pageRefresh, pageRefresh)
                // Web links stay in the app; anything that is not a page still goes to the system.
                .environment(\.openURL, OpenURLAction { url in
                    browser.open(url)
                    return .handled
                })
                .sheet(item: Binding(get: { browser.request }, set: { if $0 == nil { browser.close() } })) { request in
                    InAppBrowser(url: request.url)
                }
                .tint(.seekButtonIcon)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    await account.refresh()
                    await account.rememberCurrentAccount()
                    await runAutoSignIn()
                }
                // Keyed on the phase alone: tying it to `revision` restarted the loop on every
                // refresh, so the badge was polled far more often than every six seconds.
                .task(id: scenePhase.isPollingActive) {
                    guard scenePhase.isPollingActive else { return }
                    while !Task.isCancelled {
                        // Never queue a poll ahead of something the reader asked for.
                        if account.isLoggedIn, !account.website.isBusy {
                            await account.inbox.refreshUnread()
                        }
                        // A count is a tiny request; polling it often is what makes the badge feel live.
                        do { try await Task.sleep(for: .seconds(6)) } catch { return }
                    }
                }
                .task(id: scenePhase.isPollingActive) {
                    guard scenePhase.isPollingActive else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(300)) } catch { return }
                        guard !Task.isCancelled else { return }
                        if account.isLoggedIn { await account.refresh() }
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { backgroundedAt = .now }
                    if phase == .active {
                        let away = backgroundedAt.map { Date.now.timeIntervalSince($0) } ?? 0
                        // Rebuilding on every return forced a full site load before the next
                        // action, which made sending hang; only a long absence needs it.
                        let wasAwayLong = away > 60
                        if wasAwayLong { account.website.resetPage() }
                        else if backgroundedAt != nil { account.website.markNeedsLivenessCheck() }
                        backgroundedAt = nil
                        Task {
                            // The first request on a rebuilt page can fail while the network and the
                            // web view come back; one quiet retry keeps the offline notice away.
                            if wasAwayLong { try? await Task.sleep(for: .milliseconds(400)) }
                            await account.refresh()
                            if wasAwayLong {
                                try? await Task.sleep(for: .milliseconds(1200))
                                await account.refresh()
                            }
                            if account.isLoggedIn { await account.inbox.refreshUnread() }
                            await runAutoSignIn()
                        }
                    }
                }
                #if targetEnvironment(macCatalyst)
                .environment(macToolbar)
                .macWindowToolbar(macToolbar)
                // Narrower than this, the feed's search bar and the thread's cards start to crowd.
                .frame(minWidth: 400, minHeight: 560)
                .modifier(MacUpdatePrompts(updater: updater))
                .task(id: scenePhase.isPollingActive) {
                    if scenePhase.isPollingActive { await updater.checkWhileActive() }
                }
                #endif
        }
        #if targetEnvironment(macCatalyst)
        .windowResizability(.contentMinSize)
        #endif
        // One window is enough, and ⌘N starts a new post instead of opening another window.
        .commands {
            #if targetEnvironment(macCatalyst)
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { Task { await updater.check(manual: true) } }
                    .disabled(updater.busy || updater.prompt != nil)
            }
            // The Mac has no in-page new post or reply buttons; their shortcuts follow the sidebar and toolbar.
            CommandGroup(replacing: .newItem) {
                Button("发布帖子") { macToolbar.requestCompose() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("帖子") {
                MacToolbarCommandButton(model: macToolbar, title: "回复", itemID: MacToolbarItem.replyID, section: .trailing)
                    .keyboardShortcut("r", modifiers: .command)
                MacToolbarCommandButton(model: macToolbar, title: "收藏", itemID: MacToolbarItem.collectionID, section: .trailing)
            }
            #else
            CommandGroup(replacing: .newItem) { }
            #endif
            CommandGroup(after: .toolbar) {
                RefreshCommandButton(pageRefresh: pageRefresh)
            }
        }
    }
}

#if targetEnvironment(macCatalyst)
/// A menu bar command that runs the matching toolbar button, and is unavailable while no page shows one.
private struct MacToolbarCommandButton: View {
    let model: MacToolbarModel
    let title: String
    let itemID: String
    let section: MacToolbarSection

    var body: some View {
        let item = model.item(itemID, in: section)
        Button(item?.label ?? title) { model.perform(itemID, in: section) }
            .disabled(item == nil)
    }
}
#endif

private struct RefreshCommandButton: View {
    let pageRefresh: PageRefreshController

    var body: some View {
        Button("刷新") {
            Task { await pageRefresh.refresh() }
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .disabled(!pageRefresh.canRefresh)
    }
}

private struct UITestDynamicTypeModifier: ViewModifier {
    #if DEBUG
    private var overrideSize: DynamicTypeSize? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-UIPreferredContentSizeCategoryName"),
              arguments.indices.contains(index + 1) else {
            return nil
        }
        let raw = arguments[index + 1]
        if let mapped = DynamicTypeSize(UIContentSizeCategory(rawValue: raw)) {
            return mapped
        }
        switch raw {
        case "UICTContentSizeCategoryAccessibilityMedium": return .accessibility1
        case "UICTContentSizeCategoryAccessibilityLarge": return .accessibility2
        case "UICTContentSizeCategoryAccessibilityExtraLarge": return .accessibility3
        case "UICTContentSizeCategoryAccessibilityExtraExtraLarge": return .accessibility4
        case "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge": return .accessibility5
        default: return nil
        }
    }
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        if let size = overrideSize {
            content.dynamicTypeSize(size)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
