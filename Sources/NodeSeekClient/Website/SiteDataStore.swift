import NodeSeekCore
import Foundation
import WebKit

@MainActor
public final class SiteDataStore {
    let reader: SiteReader

    /// Every cookie the site owns, so an account can be remembered for a later switch.
    public func siteCookies() async -> [HTTPCookie] {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
        return cookies.filter { $0.domain.lowercased().contains("nodeseek.com") }
    }

    /// Swaps the whole cookie jar for another account's, which is how switching works without
    /// signing out (signing out would invalidate the session on the server).
    public func replaceSiteCookies(_ cookies: [HTTPCookie]) async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let existing: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
        for cookie in existing where cookie.domain.lowercased().contains("nodeseek.com") {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.delete(cookie) { continuation.resume() }
            }
        }
        for cookie in cookies {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.setCookie(cookie) { continuation.resume() }
            }
        }
    }

    /// Drops the site's cookies, so the app forgets a session even when the site itself refuses
    /// to sign out (it sometimes asks for a human check first).
    public func clearSiteCookies() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
        for cookie in cookies where cookie.domain.lowercased().contains("nodeseek.com") {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                store.delete(cookie) { continuation.resume() }
            }
        }
    }
    #if DEBUG
    var responsesForUITests: [String: Data]?
    #endif
    private let loadAuthentication: @MainActor () async throws -> AuthenticationSnapshot
    private var cache = ResponseCache<SiteRequestKey>()
    /// Feed and thread pages from earlier launches, shown while fresh ones load.
    private let disk: PersistentResponseStore?
    private let defaults: UserDefaults
    private static let persistedKinds: Set<String> = ["feed", "thread"]
    private static let accountDefaultsKey = "SiteDataStore.persistedAccount"
    @MainActor
    private final class DecodedResponse {
        let data: Data
        let value: Any

        init<Value>(_ value: Value, data: Data) {
            self.data = data
            self.value = value
        }
    }

    private var requests: [SiteRequestKey: (id: UUID, task: Task<DecodedResponse, Error>)] = [:]
    private var bootstrapTask: (id: UUID, task: Task<AuthenticationSnapshot, Error>)?
    private var snapshot: AuthenticationSnapshot?
    private var bootstrapDate: Date?
    private var generation = 0
    private var identityRevision = 0

    init(
        disk: PersistentResponseStore? = PersistentResponseStore(),
        defaults: UserDefaults = .standard,
        loadAuthentication: (@MainActor () async throws -> AuthenticationSnapshot)? = nil
    ) {
        let reader = SiteReader()
        self.reader = reader
        self.loadAuthentication = loadAuthentication ?? { try await reader.account() }
        self.disk = disk
        self.defaults = defaults
    }

    public var needsWebsite: Bool { reader.needsWebsite }

    /// Rebuilds the hidden web page; call it when the app returns from a long background stay.
    public func resetPage() { reader.resetPage() }

    /// Makes sure the hidden page still answers before a send that must not hang.
    public func ensureResponsive() async { await reader.ensureResponsive() }

    /// The page is worth re-checking, e.g. after the app spent time in the background.
    public func markNeedsLivenessCheck() { reader.markNeedsLivenessCheck() }

    /// Whether a request is already using the shared page.
    public var isBusy: Bool { reader.isBusy }

    /// Per-member records behind the level badge, kept so scrolling a thread does not re-ask
    /// for the same people.
    private var userInfoCache: [Int: (info: UserInfo?, expiresAt: Date)] = [:]
    private var userInfoTasks: [Int: Task<UserInfo?, Never>] = [:]

    /// The site's own record for a member, or nil when it cannot be read.
    ///
    /// The thread payload carries no level, so the badge asks here. One request per member per
    /// ten minutes; a member that cannot be read is remembered for a minute.
    public func userInfo(id: Int) async -> UserInfo? {
        if let cached = userInfoCache[id], cached.expiresAt > .now { return cached.info }
        if let task = userInfoTasks[id] { return await task.value }

        let task = Task<UserInfo?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            defer { self.userInfoTasks[id] = nil }
            let response: UserInfoResponse? = try? await self.reader.json(path: "/api/account/getInfo/\(id)")
            let info = response?.detail
            self.userInfoCache[id] = (info: info, expiresAt: .now.addingTimeInterval(info == nil ? 60 : 600))
            return info
        }
        userInfoTasks[id] = task
        return await task.value
    }

    func bootstrap(force: Bool = false) async throws -> AuthenticationSnapshot {
        if let bootstrapTask { return try await bootstrapTask.task.value }
        if !force, let snapshot, let bootstrapDate, Date.now.timeIntervalSince(bootstrapDate) < 60 { return snapshot }
        let id = UUID()
        let epoch = generation
        let task = Task { @MainActor in
            let result = try await loadAuthentication()
            try Task.checkCancellation()
            guard generation == epoch else { throw CancellationError() }
            if snapshot?.user?.id != result.user?.id { identityDidChange() }
            snapshot = result
            persistAccount(result.user?.id)
            bootstrapDate = .now
            return result
        }
        bootstrapTask = (id, task)
        defer { if bootstrapTask?.id == id { bootstrapTask = nil } }
        return try await task.value
    }

    func observe(_ snapshot: AuthenticationSnapshot) {
        guard snapshot.ready else { return }
        if self.snapshot?.user?.id != snapshot.user?.id { identityDidChange() }
        self.snapshot = snapshot
        persistAccount(snapshot.user?.id)
        bootstrapDate = reader.authentication != nil && reader.authentication?.user?.id == snapshot.user?.id ? .now : nil
    }

    public func cached<Value: Decodable>(_ type: Value.Type = Value.self, key: SiteRequestKey, allowingStale: Bool = true) -> Value? {
        guard snapshot?.user?.id == key.userID else { return nil }
        do {
            if let value = try cache.decodedValue(type, for: key, allowingStale: allowingStale) { return value }
        } catch { return nil }
        guard allowingStale, let disk, Self.persistedKinds.contains(key.kind) else { return nil }
        // Before the site confirms who is signed in, trust the account the saved pages belong to.
        let owner = snapshot == nil ? persistedAccount : key.userID
        guard let data = disk.data(kind: key.kind, path: key.path, owner: owner) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// The account saved pages belong to; 0 is stored for a guest.
    private var persistedAccount: Int? {
        let id = defaults.integer(forKey: Self.accountDefaultsKey)
        return id == 0 ? nil : id
    }

    /// Saved pages belong to one account; a different account starts with none.
    private func persistAccount(_ userID: Int?) {
        guard let disk else { return }
        let stored = defaults.object(forKey: Self.accountDefaultsKey) as? Int
        guard stored != (userID ?? 0) else { return }
        disk.removeAll()
        defaults.set(userID ?? 0, forKey: Self.accountDefaultsKey)
    }

    func requestKey(kind: String, path: String) -> SiteRequestKey {
        .init(userID: snapshot?.user?.id, kind: kind, path: path)
    }

    private func authenticationForRead() async throws -> AuthenticationSnapshot {
        // The app checks authentication on activation and in the foreground.
        // Opening a page can use the established session without another home-page request.
        if let snapshot, reader.authentication?.user?.id == snapshot.user?.id { return snapshot }
        return try await bootstrap()
    }

    public func account<Value: Decodable>(_ resource: AccountResource, userID: Int, force: Bool = false) async throws -> Value {
        let auth = try await authenticationForRead()
        guard auth.user?.id == userID else { throw SiteError.message("登录已变化，请返回「我的」重新打开。") }
        return try await value(key: key(for: resource, viewerID: userID), lifetime: resource.lifetime, force: force) {
            try await self.reader.accountData(resource, userID: userID)
        } validate: { (result: Value) in
            if case .conversation(let peerID) = resource {
                guard (result as? ConversationData)?.belongs(to: userID, peerID: peerID) == true else {
                    throw SiteError.message("返回的会话用户不一致，请重新打开私聊。")
                }
            }
        }
    }

    func json<Value: Decodable>(path: String, requiresLogin: Bool = false, force: Bool = false, lifetime: TimeInterval = 30, expectedUserID: Int? = nil) async throws -> Value {
        let auth = try await authenticationForRead()
        if let expectedUserID, auth.user?.id != expectedUserID { throw CancellationError() }
        if requiresLogin, auth.user == nil { throw SiteError.message("请先登录后再打开。") }
        return try await value(key: .init(userID: auth.user?.id, kind: "json", path: path), lifetime: lifetime, force: force) {
            try await self.reader.jsonData(path: path, userID: requiresLogin ? auth.user?.id : nil)
        }
    }

    public func publicResource<Value: Decodable>(_ resource: AccountResource, force: Bool = false) async throws -> Value {
        guard resource.isPublic else { throw SiteError.invalidResponse }
        let auth = try await authenticationForRead()
        return try await value(key: key(for: resource, viewerID: auth.user?.id), lifetime: resource.lifetime, force: force) {
            try await self.reader.publicData(resource)
        }
    }

    public func thread(id: Int, page: Int, includeBlocked: Bool = false, force: Bool = false,
                       summary: PostSummary? = nil) async throws -> PostDetail {
        let auth = try await authenticationForRead()
        let key = threadKey(id: id, page: page, includeBlocked: includeBlocked, viewerID: auth.user?.id)
        do {
            return try await value(key: key, lifetime: 60, force: force) {
                let data = try await self.reader.threadData(id: id, page: page, includeBlocked: includeBlocked)
                try self.checkIdentity(auth)
                return data
            }
        } catch let error as PostAccessError {
            try Task.checkCancellation()
            await removeCachedThread(id: id, for: key)
            throw error
        } catch SiteError.httpStatus(404) {
            try Task.checkCancellation()
            // The site can return a generic 404 to viewers who cannot read a listed thread.
            guard let summary, summary.id == id, let access = PostAccessError.forMissingPost(summary, authentication: auth) else {
                throw SiteError.httpStatus(404)
            }
            await removeCachedThread(id: id, for: key)
            throw access
        }
    }

    private func removeCachedThread(id: Int, for request: SiteRequestKey) async {
        await invalidate(keepingRequest: request) { $0.userID == request.userID && $0.isThread(id) }
    }

    public func feed(_ route: NodeSeekRoute,includeBlocked: Bool = false, force: Bool = false) async throws -> FeedPage {
        let auth = try await authenticationForRead()
        let key = feedKey(route, includeBlocked: includeBlocked, viewerID: auth.user?.id)
        return try await value(key: key, lifetime: 15, force: force) {
            let data = try await self.reader.feedData(route,includeBlocked:includeBlocked)
            try self.checkIdentity(auth)
            return data
        }
    }

    func document<Value: Decodable>(_ url: URL, extraction: String, force: Bool = false) async throws -> Value {
        let auth = try await authenticationForRead()
        return try await value(key: .init(userID: auth.user?.id, kind: "document", path: url.absoluteString), lifetime: 60, force: force) {
            let data = try await self.reader.documentData(url, extraction: extraction)
            try self.checkIdentity(auth)
            return data
        }
    }

    private func checkIdentity(_ expected: AuthenticationSnapshot) throws {
        guard reader.authentication?.user?.id == expected.user?.id else {
            invalidate()
            bootstrapDate = nil
            throw SiteError.message("登录账号已变化，请刷新页面。")
        }
    }

    func action(path: String, body: [String: Any], userID: Int, headers: [String: String], messagePeerID: Int? = nil) async throws -> ReactionResponse {
        try await write(path: path, userID: userID, postID: body["postId"] as? Int, messagePeerID: messagePeerID) {
            try await self.reader.accountAction(path: path, body: body, userID: userID, headers: headers)
        }
    }

    func write<Value: Decodable>(path: String, userID: Int, postID: Int?, messagePeerID: Int? = nil,
                                 changesData: Bool = true, send: () async throws -> Value) async throws -> Value {
        let revision = identityRevision
        let auth = try await bootstrap()
        guard revision == identityRevision, auth.user?.id == userID else { throw CancellationError() }
        let result: Value
        #if DEBUG
        if let responsesForUITests {
            guard let data = responsesForUITests["POST \(path)"] ?? responsesForUITests[path] else {
                throw SiteError.message("Missing UI test response for POST \(path)")
            }
            result = try JSONDecoder().decode(Value.self, from: data)
        } else {
            result = try await send()
        }
        #else
        result = try await send()
        #endif
        guard revision == identityRevision else { throw CancellationError() }
        if changesData {
            await invalidate(after: path, userID: userID, postID: postID, messagePeerID: messagePeerID)
            guard revision == identityRevision else { throw CancellationError() }
        }
        return result
    }

    private func invalidate(after path: String, userID: Int, postID: Int?, messagePeerID: Int? = nil) async {
        if path.hasPrefix("/api/notification/message/") {
            let conversationPath = messagePeerID.map { AccountResource.conversation($0).path }
            await invalidate { key in
                key.kind == "messages" || key.path == Self.unreadCountPath
                    || (key.kind == "conversation" && (conversationPath == nil || key.path == conversationPath))
            }
        } else if path.hasPrefix("/api/notification/") {
            let prefix = path.split(separator: "/").dropLast().joined(separator: "/")
            await invalidate { $0.path.hasPrefix("/\(prefix)/") || $0.path == Self.unreadCountPath }
        } else if path.hasPrefix("/api/fans/") {
            await invalidate { $0.kind == "profile" || $0.path.hasPrefix("/api/fans/") }
        } else if path == "/api/statistics/collection", let postID {
            await invalidate { Self.collectionChangeAffects($0, userID: userID, postID: postID) }
        } else if path.hasPrefix("/api/attendance") {
            await invalidate { ["attendance", "credit", "profile"].contains($0.kind) || $0.path.hasPrefix("/api/progress/") }
        } else if path.hasPrefix("/api/content/") {
            await invalidate { key in
                guard key.userID == userID else { return false }
                if key.kind.hasPrefix("thread") {
                    if let postID { return key.isThread(postID) }
                    return path != "/api/content/new-discussion"
                }
                return key.kind.hasPrefix("feed") || ["topics", "replies", "collections", "credit", "profile"].contains(key.kind)
                    || key.path.hasPrefix("/api/progress/") || key.path.hasPrefix("/api/content/")
            }
        } else {
            invalidate()
        }
    }

    static func collectionChangeAffects(_ key: SiteRequestKey, userID: Int, postID: Int) -> Bool {
        guard key.userID == userID else { return false }
        return key.kind == AccountContentKind.collections.rawValue
            || key.isThread(postID)
    }

    func invalidateThread(id: Int, userID: Int) async {
        await invalidate { key in
            key.userID == userID && (key.isThread(id) || ["credit", "profile"].contains(key.kind) || key.path.hasPrefix("/api/progress/"))
        }
    }

    private func invalidate(keepingRequest: SiteRequestKey? = nil, matching shouldRemove: (SiteRequestKey) -> Bool) async {
        cache.remove(where: shouldRemove)
        for key in requests.keys.filter(shouldRemove) where key != keepingRequest {
            requests.removeValue(forKey: key)?.task.cancel()
        }
        if let disk, disk.remove(where: { shouldRemove(SiteRequestKey(userID: $0.owner, kind: $0.kind, path: $0.path)) }) {
            await disk.finishPendingWrites()
        }
    }

    public func invalidate() {
        generation += 1
        cache.removeAll()
        for request in requests.values { request.task.cancel() }
        requests.removeAll()
    }

    private func identityDidChange() {
        identityRevision += 1
        invalidate()
    }

    func resetAuthentication() {
        identityDidChange()
        disk?.removeAll()
        bootstrapTask?.task.cancel()
        bootstrapTask = nil
        snapshot = nil
        bootstrapDate = nil
        reader.resetAuthentication()
    }

    private func value<Value: Decodable>(key: SiteRequestKey, lifetime: TimeInterval, force: Bool,
                                         fetch: @escaping @MainActor () async throws -> Data,
                                         validate: ((Value) throws -> Void)? = nil) async throws -> Value {
        #if DEBUG
        if let responsesForUITests {
            guard let data = responsesForUITests[key.path] else {
                throw SiteError.message("Missing UI test response for \(key.path)")
            }
            return try JSONDecoder().decode(Value.self, from: data)
        }
        #endif
        if !force, let value = try cache.decodedValue(Value.self, for: key) { return value }
        let epoch = generation
        let request: (id: UUID, task: Task<DecodedResponse, Error>)
        if let existing = requests[key] { request = existing }
        else {
            request = (UUID(), Task { @MainActor in
                let data = try await fetch()
                try Task.checkCancellation()
                guard self.generation == epoch else { throw CancellationError() }
                let value = try JSONDecoder().decode(Value.self, from: data)
                try validate?(value)
                let response = DecodedResponse(value, data: data)
                let keepDecoded = key.kind.hasPrefix("feed") || key.kind.hasPrefix("thread")
                self.cache.insert(data, decoded: keepDecoded ? value : nil, for: key, lifetime: lifetime)
                if Self.persistedKinds.contains(key.kind) { self.disk?.insert(data, kind: key.kind, path: key.path, owner: key.userID) }
                return response
            })
            requests[key] = request
        }
        defer { if requests[key]?.id == request.id { requests[key] = nil } }
        let response = try await request.task.value
        try Task.checkCancellation()
        guard generation == epoch else { throw CancellationError() }
        if let value = response.value as? Value { return value }
        let value = try JSONDecoder().decode(Value.self, from: response.data)
        try validate?(value)
        return value
    }
}
