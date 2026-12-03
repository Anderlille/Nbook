import SwiftUI

/// UserDefaults keys shared by the feed, the thread and the settings screen.
enum DisplaySettings {
    static let density = "display.density"
    static let showsAvatar = "display.feed.showsAvatar"
    static let showsViewCount = "display.feed.showsViewCount"
    static let showsCategory = "display.feed.showsCategory"
    static let titleLines = "display.feed.titleLines"
}

/// How much chrome post cards and reply bubbles carry.
///
/// The feed and the thread read the same value, so one choice tightens the whole app.
/// `relaxed` is the shipped look; the other two trade breathing room for density.
enum ForumDensity: String, CaseIterable, Identifiable, Sendable {
    case relaxed
    case compact
    /// Compact at 70%: the tightest look that still keeps bubbles.
    case fine
    case dense

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxed: "宽松"
        case .compact: "紧凑"
        case .fine: "精巧"
        case .dense: "迷你"
        }
    }

    var detail: String {
        switch self {
        case .relaxed: "原版留白，气泡圆润"
        case .compact: "缩小气泡与间距，一屏多看两帖"
        case .fine: "紧凑的 70%，气泡更小更省空间"
        case .dense: "紧凑的 40%，气泡最小"
        }
    }

    /// Whether the card paints its own rounded background. `dense` leaves the row flat.
    var showsCardBackground: Bool { true }

    // MARK: - Feed rows

    var rowCornerRadius: CGFloat {
        switch self {
        case .relaxed: 22
        // Every density that keeps bubbles keeps the shipped radius; only the spacing tightens.
        case .compact: 22
        case .fine: 22
        case .dense: 22
        }
    }

    var rowPadding: CGFloat {
        switch self {
        case .relaxed: 16
        case .compact: 12
        case .fine: 8
        case .dense: 8
        }
    }

    /// Post titles shrink with the density so a tight card does not stay headline-sized.
    var titleSize: CGFloat {
        switch self {
        case .relaxed: 17
        case .compact: 16
        case .fine: 15
        case .dense: 14
        }
    }

    var rowContentSpacing: CGFloat {
        switch self {
        case .relaxed: 10
        case .compact: 7
        case .fine: 5
        case .dense: 3
        }
    }

    var rowVerticalInset: CGFloat {
        switch self {
        case .relaxed: 6
        case .compact: 4
        case .fine: 3
        case .dense: 2
        }
    }

    var rowHorizontalInset: CGFloat {
        switch self {
        case .relaxed: 16
        case .compact: 12
        case .fine: 12
        case .dense: 16
        }
    }

    // MARK: - Reply bubbles

    var commentCornerRadius: CGFloat {
        switch self {
        case .relaxed: 20
        case .compact: 20
        case .fine: 20
        case .dense: 20
        }
    }

    /// The opening post has no header, so it keeps a wider gutter than a reply does.
    func commentHorizontalPadding(showsHeader: Bool) -> CGFloat {
        switch self {
        case .relaxed: showsHeader ? 16 : 20
        case .compact: showsHeader ? 12 : 14
        case .fine: showsHeader ? 8 : 10
        case .dense: showsHeader ? 8 : 9
        }
    }

    func commentTopPadding(showsHeader: Bool) -> CGFloat {
        switch self {
        case .relaxed: showsHeader ? 15 : 20
        case .compact: showsHeader ? 11 : 14
        case .fine: showsHeader ? 8 : 10
        case .dense: showsHeader ? 4 : 6
        }
    }

    var commentSpacing: CGFloat {
        switch self {
        case .relaxed: 12
        case .compact: 8
        case .fine: 6
        case .dense: 3
        }
    }

    /// The value the feed's zoom transition clips with, read outside a view body.
    static var storedRowCornerRadius: CGFloat {
        let raw = UserDefaults.standard.string(forKey: DisplaySettings.density) ?? ""
        return (ForumDensity(rawValue: raw) ?? .relaxed).rowCornerRadius
    }
}
