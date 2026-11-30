import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct AccountView: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.openURL) private var openURL
    @State private var showsVerification = false
    @State private var showsSignIn = false

    var body: some View {
        List {
            if let user = account.user {
                Section {
                    Button { openURL(user.spaceURL()) } label: { AccountIdentityHeader(user: user) }
                        .buttonStyle(.seekRow).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                Section {
                    AccountNavigationRow(title: "收藏", symbol: .inkSavedCollection, destination: .content(.collections))
                    AccountNavigationRow(title: "我的主题", symbol: .inkMyTopics, count: user.topicCount, destination: .content(.topics))
                    AccountNavigationRow(title: "我的回复", symbol: .inkMyReplies, count: user.commentCount, destination: .content(.replies))
                    NavigationLink(value: AppDestination.connections(follows: true, userID: user.id)) { SeekRowLabel(title: "我的关注", symbol: .inkFollowingList) }
                    NavigationLink(value: AppDestination.connections(follows: false, userID: user.id)) { SeekRowLabel(title: "我的粉丝", symbol: .inkFollowers) }
                } header: { SeekSectionTitle(title: "社区记录") }
                Section {
                    AccountBalances(user: user)
                        .listRowInsets(AccountBalanceMetrics.balancesRowInsets)
                        .listRowSeparator(.hidden)
                    AccountBalanceNavigationRow(
                        title: "签到",
                        symbol: .inkAttendance,
                        destination: .attendance
                    )
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + AccountBalanceMetrics.separatorLeading }
                    .listRowInsets(AccountBalanceMetrics.middleRowInsets)
                    AccountBalanceNavigationRow(
                        title: "等级与进度",
                        symbol: .inkLevelProgress,
                        progress: AccountLevel.progress(forCoins: user.coins),
                        destination: .progress
                    )
                    .listRowInsets(AccountBalanceMetrics.lastRowInsets)
                } header: { SeekSectionTitle(title: "鸡腿与星尘") }
                .listRowBackground(Color.seekCard)
                Section {
                    NavigationLink(value: AppDestination.rulings(recordID: nil)) { SeekRowLabel(title: "管理记录", symbol: .inkRulings) }
                    NavigationLink(value: AppDestination.invitations(userID: user.id)) { SeekRowLabel(title: "邀请朋友", symbol: .inkInvite) }
                }
            } else if !account.hasLoaded {
                Section {
                    if account.isRefreshing {
                        HStack { ProgressView(); Text("正在读取登录状态").foregroundStyle(.secondary) }
                    } else {
                        let failure = account.failure
                        VStack(alignment: .leading, spacing: 4) {
                            Text(failure.map { $0.kind == .other ? "暂时无法确认登录状态" : $0.title } ?? "暂时无法确认登录状态")
                                .font(.headline)
                            if let failure {
                                Text(failure.advice).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        Button { Task { await account.refresh(force: true) } } label: {
                            SeekRowLabel(title: "重试", symbol: .inkRetry)
                        }
                    }
                    // Only the website inside the app shares its cookies with the app, so the check is finished there.
                    if account.failure?.kind == .verificationRequired {
                        Button { showsVerification = true } label: { SeekRowLabel(title: "打开官网完成验证", symbol: .inkVerifySite) }
                    } else if account.failure?.kind != .offline { // Offline, the website can't load either.
                        Button { Browser.open(NodeSeekRoute.home.url) } label: { SeekRowLabel(title: "打开官网", symbol: .inkWebsite, opensExternally: true) }
                    }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        Image(.inkMyAccount).font(.largeTitle).foregroundStyle(Color.seekGreen)
                        Text("登录 NodeSeek").font(.title2.bold())
                        Text("登录后可以回复、点赞和投喂鸡腿。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("登录", image: .inkSignIn) { showsSignIn = true }
                            .buttonStyle(.seekPill)
                    }
                    // The symbol's frame carries a few points of air above its glyph; trim the top to match the button below.
                    .padding(.top, 8).padding(.bottom, 12)
                }
            }
            // Signed in, but the latest check failed: the page still shows what was read before.
            if account.hasLoaded, let error = account.error {
                Section {
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                    Button("重新读取登录状态", image: .inkRefreshAccount) { Task { await account.refresh() } }
                        .disabled(account.isRefreshing)
                }
            }
            Section {
                NavigationLink(value: AppDestination.communityTools) { SeekRowLabel(title: "社区工具", symbol: .inkToolbox) }
            }
            Section {
                Button { Browser.open(NodeSeekRoute.home.url) } label: {
                    SeekRowLabel(title: "NodeSeek 官网", symbol: .inkWebsite, opensExternally: true)
                }
            } header: { SeekSectionTitle(title: "关于") }
        }
        .seekGroupedList()
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // The navigation bar draws the glass circle; a hairline on top keeps its edge crisp.
                NavigationLink(value: AccountDestination.settings) {
                    Image(.inkSettings)
                        .font(.headline.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .overlay {
                            Circle().strokeBorder(Color.seekInk.opacity(0.16), lineWidth: 0.5)
                                .allowsHitTesting(false)
                        }
                }
                .accessibilityLabel("账号设置")
            }
        }
        .refreshable { await account.refresh(force: true) }
        .menuRefreshable { await account.refresh(force: true) }
        .task { await account.refresh() }
        .sheet(isPresented: $showsVerification) { WebsiteView(initialURL: NodeSeekRoute.home.url) }
        .sheet(isPresented: $showsSignIn) { SignInView() }
    }
}
