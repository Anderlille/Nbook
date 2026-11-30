import Foundation

public struct ForumUser: Decodable, Sendable {
    public let uid: Int
    public let name: String
    public let avatar: String?
    /// The site's own label for this poster in the current thread, e.g. 楼主.
    public let info: String?
    public let isOp: Bool?
    /// Badges the site attaches to the account, e.g. 管理, 禁言 or 已停用.
    public let roles: [ForumRole]?
    /// Only some payloads carry a level; when it is absent the badge is simply left out.
    public let level: Int?

    public var avatarURL: URL? { avatar.flatMap { URL(string: $0, relativeTo: NodeSeekRoute.origin)?.absoluteURL } ?? NodeSeekRoute.origin.appending(path: "avatar/\(uid).png") }

    public init(uid: Int, name: String, avatar: String? = nil,
                info: String? = nil, isOp: Bool? = nil,
                roles: [ForumRole]? = nil, level: Int? = nil) {
        self.uid = uid
        self.name = name
        self.avatar = avatar
        self.info = info
        self.isOp = isOp
        self.roles = roles
        self.level = level
    }

    private enum CodingKeys: String, CodingKey {
        case uid, name, avatar, info, isOp, roles, level
    }

    /// The extra fields are decoded leniently: the site is free to change or drop them, and a
    /// mismatch there must not fail the whole thread.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = try container.decode(Int.self, forKey: .uid)
        name = try container.decode(String.self, forKey: .name)
        avatar = try? container.decodeIfPresent(String.self, forKey: .avatar)
        info = try? container.decodeIfPresent(String.self, forKey: .info)
        isOp = try? container.decodeIfPresent(Bool.self, forKey: .isOp)
        roles = try? container.decodeIfPresent([ForumRole].self, forKey: .roles)
        level = try? container.decodeIfPresent(Int.self, forKey: .level)
    }
}

/// One badge the site shows next to a poster's name.
public struct ForumRole: Decodable, Sendable, Hashable {
    public let name: String
    public let displayText: String?

    public init(name: String, displayText: String? = nil) {
        self.name = name
        self.displayText = displayText
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case displayText = "display_text"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? container.decode(String.self, forKey: .name)) ?? ""
        displayText = try? container.decodeIfPresent(String.self, forKey: .displayText)
    }
}
