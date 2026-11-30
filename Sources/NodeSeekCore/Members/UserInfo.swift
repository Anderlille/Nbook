import Foundation

/// The site's per-user record behind `/api/account/getInfo/{uid}`.
///
/// The thread payload does not carry a level, so the badge reads it from here instead.
public struct UserInfo: Decodable, Sendable {
    public let rank: Int?
    public let coin: Int?
    public let nPost: Int?
    public let nComment: Int?
    public let fans: Int?
    public let stardust: Int?
    public let createdAt: String?

    private enum CodingKeys: String, CodingKey {
        case rank, coin, nPost, nComment, fans, stardust
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rank = Self.number(container, .rank)
        coin = Self.number(container, .coin)
        nPost = Self.number(container, .nPost)
        nComment = Self.number(container, .nComment)
        fans = Self.number(container, .fans)
        stardust = Self.number(container, .stardust)
        createdAt = try? container.decodeIfPresent(String.self, forKey: .createdAt)
    }

    /// The site has sent some of these as strings; either form is accepted so one odd field
    /// cannot cost the whole record.
    private static func number(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return value }
        if let text = try? container.decodeIfPresent(String.self, forKey: key) { return Int(text) }
        return nil
    }
}

public struct UserInfoResponse: Decodable, Sendable {
    public let success: Bool
    public let detail: UserInfo?

    private enum CodingKeys: String, CodingKey {
        case success, detail
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = (try? container.decodeIfPresent(Bool.self, forKey: .success)) ?? true
        detail = try? container.decodeIfPresent(UserInfo.self, forKey: .detail)
    }
}
