import SwiftUI

/// UserDefaults keys shared by the feed, the thread and the settings screen.
enum DisplaySettings {
    static let density = "display.density"
    static let showsAvatar = "display.feed.showsAvatar"
    static let showsViewCount = "display.feed.showsViewCount"
    static let showsCategory = "display.feed.showsCategory"
    static let titleLines = "display.feed.titleLines"
    /// The community's last chosen sort, restored on the next launch.
    static let feedSort = "display.feed.sort"
}

/// How much chrome post cards and reply bubbles carry.
///
/// The feed and the thread read the same value, so one choice tightens the whole app.
/// `relaxed` is the shipped look; the others trade breathing room for density, and every one of
/// them keeps the bubble.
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

    /// Every measurement for one density, in one place: the four rows below read side by side, so a
    /// value can be tuned without hunting through a dozen switches.
    private struct Metrics {
        let rowCornerRadius: CGFloat
        let rowPadding: CGFloat
        let titleSize: CGFloat
        let rowContentSpacing: CGFloat
        let rowVerticalInset: CGFloat
        let rowHorizontalInset: CGFloat
        let commentCornerRadius: CGFloat
        let commentHorizontal: (header: CGFloat, plain: CGFloat)
        let commentTop: (header: CGFloat, plain: CGFloat)
        let commentSpacing: CGFloat
    }

    private var metrics: Metrics {
        switch self {
        case .relaxed:
            Metrics(rowCornerRadius: 22, rowPadding: 16, titleSize: 17, rowContentSpacing: 10,
                    rowVerticalInset: 6, rowHorizontalInset: 16, commentCornerRadius: 20,
                    commentHorizontal: (16, 20), commentTop: (15, 20), commentSpacing: 12)
        case .compact:
            Metrics(rowCornerRadius: 22, rowPadding: 12, titleSize: 16, rowContentSpacing: 7,
                    rowVerticalInset: 4, rowHorizontalInset: 12, commentCornerRadius: 20,
                    commentHorizontal: (12, 14), commentTop: (11, 14), commentSpacing: 8)
        case .fine:
            Metrics(rowCornerRadius: 22, rowPadding: 8, titleSize: 15, rowContentSpacing: 5,
                    rowVerticalInset: 3, rowHorizontalInset: 12, commentCornerRadius: 20,
                    commentHorizontal: (8, 10), commentTop: (8, 10), commentSpacing: 6)
        case .dense:
            Metrics(rowCornerRadius: 22, rowPadding: 12, titleSize: 14, rowContentSpacing: 3,
                    rowVerticalInset: 2, rowHorizontalInset: 16, commentCornerRadius: 20,
                    commentHorizontal: (11, 12), commentTop: (4, 6), commentSpacing: 3)
        }
    }

    // MARK: - Feed rows

    var rowCornerRadius: CGFloat { metrics.rowCornerRadius }
    var rowPadding: CGFloat { metrics.rowPadding }
    /// Post titles shrink with the density so a tight card does not stay headline-sized.
    var titleSize: CGFloat { metrics.titleSize }
    var rowContentSpacing: CGFloat { metrics.rowContentSpacing }
    var rowVerticalInset: CGFloat { metrics.rowVerticalInset }
    var rowHorizontalInset: CGFloat { metrics.rowHorizontalInset }

    // MARK: - Reply bubbles

    var commentCornerRadius: CGFloat { metrics.commentCornerRadius }

    /// The opening post has no header, so it keeps a wider gutter than a reply does.
    func commentHorizontalPadding(showsHeader: Bool) -> CGFloat {
        let gutter = metrics.commentHorizontal
        return showsHeader ? gutter.header : gutter.plain
    }

    func commentTopPadding(showsHeader: Bool) -> CGFloat {
        let top = metrics.commentTop
        return showsHeader ? top.header : top.plain
    }

    var commentSpacing: CGFloat { metrics.commentSpacing }

    /// The value the feed's zoom transition clips with, read outside a view body.
    static var storedRowCornerRadius: CGFloat {
        let raw = UserDefaults.standard.string(forKey: DisplaySettings.density) ?? ""
        return (ForumDensity(rawValue: raw) ?? .relaxed).rowCornerRadius
    }
}
