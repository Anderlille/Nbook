import NodeSeekCore
import SwiftUI

/// One member row in the feed's search results.
struct SearchedMemberRow: View {
    let member: SearchedMember
    let isCurrentUser: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(DisplaySettings.density) private var density: ForumDensity = .relaxed

    private var avatarURL: URL {
        NodeSeekRoute.origin.appending(path: "avatar/\(member.id).png")
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    AvatarView(name: member.member_name, url: avatarURL, size: CommunityMetrics.avatarSize)
                    detailStack
                }
            } else {
                HStack(alignment: .center, spacing: CommunityMetrics.rowSpacing) {
                    AvatarView(name: member.member_name, url: avatarURL, size: CommunityMetrics.avatarSize)
                    detailStack
                    Spacer(minLength: 8)
                }
            }
        }
        .frame(minHeight: CommunityMetrics.avatarSize)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.seekCard, in: RoundedRectangle(cornerRadius: density.rowCornerRadius, style: .continuous))
    }

    private var detailStack: some View {
        VStack(alignment: .leading, spacing: CommunityMetrics.rowLineSpacing) {
            HStack(spacing: 6) {
                Text(member.member_name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.seekInk)
                    .lineLimit(1)
                if isCurrentUser {
                    SettingsStatusPill(text: "我", active: true)
                }
            }

            Text(member.metadataText)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)

            if let bio = member.trimmedBio {
                Text(bio)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.top, 1)
            }
        }
    }
}
