import Foundation

public struct MemberSearchResponse: Decodable, Sendable {
    public let memberList: [SearchedMember]

    public init(memberList: [SearchedMember]) {
        self.memberList = memberList
    }
}

public struct SearchedMember: Decodable, Sendable, Identifiable, Equatable {
    public let member_id: Int
    public let member_name: String
    public let bio: String?
    public let coin: Int?
    public var id: Int { member_id }

    public init(member_id: Int, member_name: String, bio: String? = nil, coin: Int? = nil) {
        self.member_id = member_id
        self.member_name = member_name
        self.bio = bio
        self.coin = coin
    }

    public var level: Int? {
        AccountLevel.from(coins: coin)
    }

    public var spaceURL: URL {
        NodeSeekRoute.origin.appending(path: "space/\(member_id)")
    }

    public var trimmedBio: String? {
        guard let trimmed = bio?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public var metadataText: String {
        var parts = ["UID \(String(member_id))"]
        if let level {
            parts.append("Lv \(level)")
        }
        return parts.joined(separator: " · ")
    }
}
