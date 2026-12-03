import NodeSeekCore
import SwiftUI

struct PostMetadata: View {
    enum Placement {
        case card(Date?)
        case preview
    }

    let post: PostSummary
    var placement: Placement = .preview
    /// The feed lets readers drop the view count and the category pill to shorten each card.
    var showsViewCount = true
    var showsCategory = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            switch placement {
            case .card(let date):
                cardMetadata(date: date).font(.caption)
            case .preview:
                previewMetadata.font(.footnote)
            }
        }
        .foregroundStyle(.secondary)
    }

    private func cardMetadata(date: Date?) -> some View {
        let showsRankRow = (post.rank ?? 0) > 0 || (showsCategory && !post.category.isEmpty)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                statsAndTime(date: date)
                category
                Spacer(minLength: 0)
                rank
            }
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    statsAndTime(date: date)
                    VStack(alignment: .leading, spacing: 6) {
                        counts(spacing: 12)
                        timestamp(date)
                    }
                }
                if showsRankRow {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            rank
                            category
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            rank
                            category
                        }
                    }
                }
            }
        }
    }

    private func statsAndTime(date: Date?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            counts(spacing: 12)
            timestamp(date)
        }
    }

    private var previewMetadata: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            counts(spacing: 16)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            rank
            if post.pinned { PostPinLabel() }
        }
    }

    @ViewBuilder private var rank: some View {
        if let rank = post.rank, rank > 0 { PostRankLabel(rank: rank).fixedSize() }
    }

    @ViewBuilder private var category: some View {
        if showsCategory, !post.category.isEmpty {
            let tint = Color.categoryTint(post.categoryKey)
            Text(post.category)
                .fontWeight(.semibold)
                .foregroundStyle(tint)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(tint.opacity(0.12), in: .capsule)
                .fixedSize()
        }
    }

    @ViewBuilder private func timestamp(_ date: Date?) -> some View {
        if let date {
            // A style-based text, not a format-based one: SwiftUI keeps the former up to date on
            // its own, while the latter is frozen at whatever it read when the row was built.
            (Text(date, style: .relative) + Text("前"))
                .monospacedDigit().fixedSize()
        }
    }

    private func counts(spacing: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            stat(post.replies, image: .inkReplyCount)
            if showsViewCount, post.views > 0 { stat(post.views, image: .inkReadCount) }
        }
    }

    private func stat(_ value: Int, image: ImageResource) -> some View {
        HStack(spacing: 4) {
            Image(image).imageScale(.small)
            Text(value, format: .number.notation(.compactName)).monospacedDigit()
        }
        .lineLimit(1).fixedSize()
    }
}
