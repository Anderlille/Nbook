import NodeSeekClient
import NodeSeekCore
import SwiftUI

/// Level and role badges for a poster, drawn with the same chip the thread already uses for 楼主.
///
/// The site decides what a badge says: every entry in `roles` is drawn as-is, so 管理, 版主,
/// 交易中介, 禁言 or 已停用 all appear without the app naming them individually.
struct UserBadges: View {
    let user: ForumUser
    var showsLevel = true
    @Environment(AccountSession.self) private var account
    @State private var fetchedLevel: Int?

    private struct Badge: Identifiable {
        let id: String
        let title: String
        let tint: Color
    }

    private var level: Int? { user.level ?? fetchedLevel ?? LevelStore.shared.cached(user.uid) }

    private var badges: [Badge] {
        var result: [Badge] = []
        if showsLevel, let level {
            result.append(Badge(id: "level", title: "Lv \(level)", tint: .seekGreen))
        }
        // The site's own label for this poster, e.g. 楼主. The reply header already draws that
        // one for the thread's author, so it is skipped here.
        if let info = user.info?.trimmingCharacters(in: .whitespacesAndNewlines),
           !info.isEmpty, info != "楼主" {
            // Orange keeps the member's own tag apart from the green level chip.
            result.append(Badge(id: "info", title: info, tint: .orange))
        }
        for (index, role) in (user.roles ?? []).enumerated() {
            let title = roleTitle(role)
            // 楼主 is drawn by the header itself; skip a duplicate if the site sends it as a role too.
            guard !title.isEmpty, title != "楼主" else { continue }
            result.append(Badge(id: "role-\(index)", title: title, tint: tint(for: role)))
        }
        return result
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(badges) { badge in
                CommentBadge(title: badge.title, tint: badge.tint)
            }
        }
        .fixedSize()
        // The thread payload carries no level, so it is read once per member on screen.
        .task(id: user.uid) { await loadLevel() }
    }

    private func loadLevel() async {
        guard showsLevel, user.level == nil, account.isLoggedIn else { return }
        if let known = LevelStore.shared.cached(user.uid) { fetchedLevel = known; return }
        // A recycled row must not keep showing the previous member's level while the next loads.
        fetchedLevel = nil
        fetchedLevel = await LevelStore.shared.level(for: user.uid, using: account.website)
    }

    /// The site usually sends a label; a bare slug is translated when it is a known one.
    private func roleTitle(_ role: ForumRole) -> String {
        let text = (role.displayText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        return Self.fallbackTitles[role.name.lowercased()] ?? role.name
    }

    /// Labels the site is known to use, for the case where only a slug arrives.
    private static let fallbackTitles: [String: String] = [
        "admin": "管理",
        "moderator": "版主",
        "owner": "服主",
        "host": "服主",
        "founder": "服主",
        "dev": "开发者",
        "middleman": "交易中介",
        "trader": "交易中介",
        "blogger": "博主",
        "blog": "博主",
        "merchant": "商家",
        "sponsor": "赞助",
    ]

    /// Moderation and account states read as warnings; everything else is an ordinary badge.
    private func tint(for role: ForumRole) -> Color {
        let text = ((role.displayText ?? "") + " " + role.name).lowercased()
        let warnings = ["禁言", "停用", "封禁", "封号", "骗子", "欺诈", "ban", "mute", "scam", "suspend", "block"]
        return warnings.contains(where: text.contains) ? .red : .seekGreen
    }
}
