import NodeSeekCore
import SwiftUI

struct PostRow: View {
    let post: PostSummary
    var isSelected = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize: CGFloat = 33
    @AppStorage(DisplaySettings.density) private var density: ForumDensity = .relaxed
    @AppStorage(DisplaySettings.showsAvatar) private var showsAvatar = true
    @AppStorage(DisplaySettings.showsViewCount) private var showsViewCount = true
    @AppStorage(DisplaySettings.showsCategory) private var showsCategory = true
    @AppStorage(DisplaySettings.titleLines) private var titleLines = 3

    /// The zoom transition clips with the card's corner, so it follows the chosen density.
    static var cornerRadius: CGFloat { ForumDensity.storedRowCornerRadius }

    /// The pinned carousel sits this far below its top edge to line up with the first row.
    static var listVerticalInset: CGFloat {
        let raw = UserDefaults.standard.string(forKey: DisplaySettings.density) ?? ""
        return (ForumDensity(rawValue: raw) ?? .relaxed).rowVerticalInset
    }

    /// Accessibility sizes keep the whole title; otherwise the reader's line budget applies.
    private var titleLineLimit: Int? {
        guard !typeSize.isAccessibilitySize else { return nil }
        return post.pinned ? min(titleLines, 2) : titleLines
    }

    var body: some View {
        let date = post.parsedActivityDate
        let shape = RoundedRectangle(cornerRadius: density.rowCornerRadius, style: .continuous)
        HStack(alignment: .top, spacing: 10) {
            if showsAvatar {
                AvatarView(name: post.author, url: post.avatarURL, size: min(avatarSize, 48))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(post.title)
                    .font(.system(size: density.titleSize, weight: .semibold))
                    .foregroundStyle(Color.seekInk)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .lineLimit(titleLineLimit)
                    .fixedSize(horizontal: false, vertical: true)
                authorLine
                PostMetadata(post: post, placement: .card(date),
                             showsViewCount: showsViewCount, showsCategory: showsCategory)
            }
        }
        .padding(density.rowPadding)
        // In the pinned carousel every card takes the tallest card's height; centring keeps the
        // spare height split evenly above and below instead of opening a gap under a short title.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            if density.showsCardBackground {
                shape.fill(Color.seekCard)
                    .overlay {
                        if isSelected {
                            shape.fill(Color.seekGreen.opacity(0.06))
                        }
                    }
            } else if isSelected {
                shape.fill(Color.seekGreen.opacity(0.06))
            }
        }
        .overlay {
            if isSelected {
                shape.strokeBorder(Color.seekGreen.opacity(0.3), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect(cornerRadius: density.rowCornerRadius))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: density.rowCornerRadius))
        .contentShape(.hoverEffect, .rect(cornerRadius: density.rowCornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(date: date))
    }

    /// The author sits under the title, so the card leads with the post itself.
    private var authorLine: some View {
        HStack(spacing: 6) {
            Text(post.author)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            // Read the pin together with the author, not alone in the corner.
            if post.pinned {
                PostPinLabel()
            }
            Spacer(minLength: 0)
        }
    }

    private func accessibilityText(date: Date?) -> String {
        var parts: [String] = []
        if post.pinned { parts.append("置顶") }
        parts.append(post.title)
        if let rank = post.rank, rank > 0 { parts.append(PostRankLabel.title(for: rank)) }
        if !post.author.isEmpty { parts.append(post.author) }
        if showsCategory, !post.category.isEmpty { parts.append(post.category) }
        if let date { parts.append(date.formatted(.relative(presentation: .named))) }
        parts.append("\(post.replies) 条回复")
        if showsViewCount, post.views > 0 { parts.append("\(post.views) 次浏览") }
        return parts.joined(separator: "，")
    }
}

extension View {
    /// List row chrome for a `PostRow` card floating on the canvas.
    func postCardRow() -> some View {
        modifier(PostCardRowChrome())
    }
}

/// The card floats on the canvas in the relaxed and compact densities; the dense one lets the
/// list's own separators do the dividing instead.
private struct PostCardRowChrome: ViewModifier {
    @AppStorage(DisplaySettings.density) private var density: ForumDensity = .relaxed

    func body(content: Content) -> some View {
        content
            .listRowSeparator(density.showsCardBackground ? .hidden : .visible)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: density.rowVerticalInset,
                                      leading: density.rowHorizontalInset,
                                      bottom: density.rowVerticalInset,
                                      trailing: density.rowHorizontalInset))
    }
}
