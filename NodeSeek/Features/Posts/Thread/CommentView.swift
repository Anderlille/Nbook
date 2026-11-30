import NodeSeekCore
import SwiftUI

struct CommentView: View {
    let comment: ForumComment
    var showsHeader = true
    /// The thread draws one surface for the whole discussion, so replies hand their card back.
    var drawsCard = true
    var isAuthor = false
    var isBusy = false
    var actionsDisabled = false
    var canEdit = false
    var canPin = false
    /// Owned by the thread, so a scroll or a tap anywhere else can fold it.
    @Binding var actionsExpanded: Bool
    @Binding var pendingReaction: PendingReaction?
    @Binding var showsReactionConfirmation: Bool
    var onReply: (Bool) -> Void = { _ in }
    var onEdit: () -> Void = { }
    var onPin: () -> Void = { }
    let onOpenImages: (ImageGallery) -> Void
    let onConfirmReaction: (PendingReaction) -> Void
    let onReact: (CommentReaction) -> Void

    @AppStorage(DisplaySettings.density) private var density: ForumDensity = .relaxed

    private var horizontalPadding: CGFloat { density.commentHorizontalPadding(showsHeader: showsHeader) }

    /// The pinned reply gets a quiet outline; hot replies arrive in runs, so their badge is enough.
    private var highlightTint: Color? {
        showsHeader && comment.pined == true ? .seekGreen : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsHeader { header }
            if comment.blocked {
                Label("来自已屏蔽的用户", image: .inkBlockedComment).font(.caption).foregroundStyle(.secondary)
            }
            // Measure the opening post as one card so image updates don't shift its beginning.
            ForumMarkdown(markdown: comment.markdown, loadsBlocksOnScroll: showsHeader, onOpenImages: onOpenImages)
                .environment(\.defersForumImagesUntilVisible, !showsHeader)
                .environment(\.selectsMarkdownText, true)
            if let html = comment.signature {
                CommentSignatureView(html: html, floor: comment.floorIndex)
            }
            CommentActionBar(comment: comment, date: showsHeader ? comment.time.date : nil,
                             isBusy: isBusy, actionsDisabled: actionsDisabled,
                             canEdit: canEdit, canPin: canPin, isExpanded: $actionsExpanded,
                             pendingReaction: $pendingReaction, showsReactionConfirmation: $showsReactionConfirmation,
                             onReply: onReply, onEdit: onEdit, onPin: onPin,
                             onConfirmReaction: onConfirmReaction, onReact: onReact,
                             trailingInset: horizontalPadding)
                .padding(.top, DockMetrics.bodyGap - 8)
                // The opened dock floats over the text above it.
                .zIndex(1)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, density.commentTopPadding(showsHeader: showsHeader))
        .padding(.bottom, DockMetrics.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if showsHeader, drawsCard, density.showsCardBackground {
                let shape = RoundedRectangle(cornerRadius: density.commentCornerRadius, style: .continuous)
                shape.fill(Color.seekCard)
                    .overlay { if let highlightTint { shape.fill(highlightTint.opacity(0.04)) } }
            }
        }
        .overlay {
            if let highlightTint {
                RoundedRectangle(cornerRadius: density.commentCornerRadius, style: .continuous)
                    .strokeBorder(highlightTint.opacity(0.28), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        // Inside the shared surface a hairline is the only thing separating one reply from the next.
        .overlay(alignment: .top) {
            if showsHeader, !drawsCard, density.showsCardBackground {
                Rectangle().fill(Color.seekHairline).frame(height: 0.5)
                    .padding(.horizontal, horizontalPadding)
            }
        }
        // Without the bubble, a hairline is what keeps one reply from running into the next.
        .overlay(alignment: .bottom) {
            if showsHeader, !density.showsCardBackground {
                Rectangle().fill(Color.seekHairline).frame(height: 0.5)
            }
        }
        // Lets the design tests measure the card's edges; VoiceOver still reads each part on its own.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comment-\(comment.floorIndex)")
    }

    private var header: some View {
        HStack(spacing: 8) {
            NavigationLink(value: MemberDestination.profile(comment.poster.uid)) {
                HStack(spacing: 8) {
                    AvatarView(name: comment.poster.name, url: comment.poster.avatarURL, size: 26)
                    Text(comment.poster.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.seekInk)
                        .lineLimit(1)
                    if isAuthor { CommentBadge(title: "楼主", tint: .seekGreen) }
                    UserBadges(user: comment.poster)
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle().inset(by: -7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isAuthor ? "查看楼主 \(comment.poster.name) 的主页" : "查看 \(comment.poster.name) 的主页")
            CommentFloorMark(floor: comment.floorIndex, isPinned: comment.pined == true, isHot: comment.hot == true)
            Spacer(minLength: 0)
        }
    }
}
