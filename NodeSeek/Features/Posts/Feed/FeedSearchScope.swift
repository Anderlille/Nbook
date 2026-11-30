import SwiftUI

/// What the feed's search field looks through.
enum FeedSearchScope: String, CaseIterable, Identifiable, Sendable {
    case posts
    case users

    var id: String { rawValue }

    var title: String {
        switch self {
        case .posts: "帖子"
        case .users: "用户"
        }
    }

    var prompt: String {
        switch self {
        case .posts: "搜索帖子"
        case .users: "搜索用户"
        }
    }
}
