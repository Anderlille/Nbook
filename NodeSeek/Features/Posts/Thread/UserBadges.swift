import NodeSeekCore
import SwiftUI

/// Level and role badges for a poster, drawn with the same chip the thread already uses for 楼主.
struct UserBadges: View {
    let user: ForumUser
    var showsLevel = true

    private struct Badge: Identifiable {
        let id: String
        let title: String
        let tint: Color
    }

    private var badges: [Badge] {
        var result: [Badge] = []
        if showsLevel, let level = user.level {
            result.append(Badge(id: "level", title: "Lv \(level)", tint: .seekGreen))
        }
        for (index, role) in (user.roles ?? []).enumerated() {
            let title = (role.displayText ?? role.name).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            result.append(Badge(id: "role-\(index)", title: title, tint: tint(for: role)))
        }
        return result
    }

    var body: some View {
        if !badges.isEmpty {
            HStack(spacing: 4) {
                ForEach(badges) { badge in
                    CommentBadge(title: badge.title, tint: badge.tint)
                }
            }
            .fixedSize()
        }
    }

    /// Moderation and account states read as warnings; everything else is an ordinary badge.
    private func tint(for role: ForumRole) -> Color {
        let text = ((role.displayText ?? "") + " " + role.name).lowercased()
        let warnings = ["禁言", "停用", "封禁", "封号", "骗子", "欺诈", "ban", "mute", "scam", "suspend", "block"]
        return warnings.contains(where: text.contains) ? .red : .seekGreen
    }
}
