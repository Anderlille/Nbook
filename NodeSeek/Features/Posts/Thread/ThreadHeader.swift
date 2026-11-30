import NodeSeekCore
import SwiftUI

struct ThreadHeader: View {
    let post: PostSummary
    let detail: PostDetail?
    let createdDate: Date?
    let showsRank: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var categoryTitle: String { detail?.categoryWord ?? post.category }

    /// The opening reply carries the site's badges; the bare `op` object usually does not.
    private var opPoster: ForumUser? {
        detail?.comments.first(where: { $0.floorIndex == 0 })?.poster ?? detail?.op
    }

    private var authorName: String { opPoster?.name ?? post.author }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 14) {
            Text(detail?.title ?? post.title).font(.title2.bold()).foregroundStyle(Color.seekInk)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            author
            layout {
                if !categoryTitle.isEmpty {
                    SeekCategoryLabel(title: categoryTitle, category: detail?.category ?? post.categoryKey)
                        .fixedSize()
                }
                if let date = createdDate ?? detail?.comments.first(where: { $0.floorIndex == 0 })?.time.date {
                    PostTimestamp(date: date)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if showsRank, let rank = detail?.rank ?? post.rank, rank > 0 {
                    PostRankLabel(rank: rank).font(.footnote)
                }
            }
            Divider().overlay(Color.seekHairline)
        }.padding(.horizontal, 20).padding(.top, 20)
    }

    /// The author lives inside the post's card, together with the badges the site reports.
    @ViewBuilder private var author: some View {
        let label = HStack(spacing: 8) {
            AvatarView(name: authorName, url: opPoster?.avatarURL ?? post.avatarURL, size: 32)
            Text(authorName).font(.subheadline.weight(.semibold)).foregroundStyle(Color.seekInk).lineLimit(1)
            CommentBadge(title: "楼主", tint: .seekGreen)
            if let opPoster {
                UserBadges(user: opPoster)
            }
            Spacer(minLength: 0)
        }
        if let id = opPoster?.uid ?? post.authorID {
            NavigationLink(value: MemberDestination.profile(id)) { label.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityLabel("查看 \(authorName) 的主页")
        } else if !authorName.isEmpty {
            label
        }
    }
}
