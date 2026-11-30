import NodeSeekClient
import NodeSeekCore
import SwiftUI

/// Member results for the feed's search field, drawn in place of the post list.
struct FeedMemberSearchResults: View {
    let query: String
    @Environment(AccountSession.self) private var account
    @State private var loader = ResourceLoader<MemberSearchResponse>()

    private var isSignedOut: Bool { account.hasLoaded && !account.isLoggedIn }

    var body: some View {
        Group {
            if isSignedOut {
                ContentUnavailableView("按用户名查找需要先登录",
                                       image: .inkMemberLogin,
                                       description: Text("登录后可以检索社区成员；已知 UID 时可到「社区工具 → 查找用户」直接打开主页。"))
            } else if let failure = loader.error, loader.value == nil {
                VStack(spacing: 10) {
                    Text(failure.title).font(.headline)
                    Text(failure.advice).font(.subheadline).foregroundStyle(.secondary)
                    Button("重试") { Task { await load(force: true) } }
                        .buttonStyle(.seekPill)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else if let result = loader.value {
                if result.memberList.isEmpty {
                    ContentUnavailableView("没有找到用户",
                                           image: .inkMissingMember,
                                           description: Text("换个用户名或 UID 试试。"))
                } else {
                    ForEach(result.memberList) { member in
                        NavigationLink(value: MemberDestination.profile(member.id)) {
                            SearchedMemberRow(member: member, isCurrentUser: member.id == account.user?.id)
                        }
                        .accessibilityIdentifier("searched-member-\(String(member.id))")
                        .communityRowStyle(separatorInset: CommunityMetrics.avatarSeparatorInset)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在查找「\(query)」…").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
            }
        }
        .task(id: "\(query)|\(account.revision)") { await load() }
    }

    private func load(force: Bool = false) async {
        guard !isSignedOut else { return }
        await loader.load(account.website, .memberSearch(query), force: force)
    }
}
