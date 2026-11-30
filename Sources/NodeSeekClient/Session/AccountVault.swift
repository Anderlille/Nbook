import Foundation

/// A member the app can switch back to without asking for a password again.
///
/// NodeSeek keeps a session in cookies, not in a stored password, so the snapshot is the cookies
/// themselves. Signing out of the site would invalidate them server-side, which is why switching
/// accounts replaces the cookie jar instead of going through the sign-out endpoint.
public struct SavedAccount: Codable, Identifiable, Sendable {
    public let id: Int
    public var name: String
    public var avatarURL: String
    var cookies: [SavedCookie]

    public init(id: Int, name: String, avatarURL: String, cookies: [SavedCookie]) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.cookies = cookies
    }
}

/// One cookie flattened into plain values so it survives a trip through JSON.
public struct SavedCookie: Codable, Sendable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var expires: Date?
    var isSecure: Bool
    var isHTTPOnly: Bool

    init(_ cookie: HTTPCookie) {
        name = cookie.name
        value = cookie.value
        domain = cookie.domain
        path = cookie.path
        expires = cookie.expiresDate
        isSecure = cookie.isSecure
        isHTTPOnly = cookie.isHTTPOnly
    }

    var httpCookie: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path
        ]
        if let expires { properties[.expires] = expires }
        if isSecure { properties[.secure] = "TRUE" }
        if isHTTPOnly { properties[.init("HttpOnly")] = "TRUE" }
        return HTTPCookie(properties: properties)
    }
}

/// Keeps the cookie snapshots of every member that has signed in on this device.
@MainActor
public final class AccountVault {
    public static let shared = AccountVault()

    public private(set) var accounts: [SavedAccount] = []
    private let fileURL: URL

    public init() {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil,
                                                 create: true)) ?? URL.temporaryDirectory
        let folder = base.appending(path: "Accounts", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "accounts.json")
        load()
    }

    public func account(id: Int) -> SavedAccount? {
        accounts.first { $0.id == id }
    }

    /// Adds the account, or refreshes the snapshot when it is already known.
    public func upsert(_ account: SavedAccount) {
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = account
        } else {
            accounts.append(account)
        }
        persist()
    }

    public func remove(id: Int) {
        accounts.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([SavedAccount].self, from: data) else { return }
        accounts = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}
