import Foundation
import NodeSeekCore

extension AccountSession {
    /// Snapshots the signed-in member's cookies, so this account can be switched back to later
    /// without a password. Cheap enough to call whenever a session is confirmed.
    public func rememberCurrentAccount() async {
        guard let user else { return }
        let cookies = await website.siteCookies()
        guard !cookies.isEmpty else { return }
        AccountVault.shared.upsert(
            SavedAccount(id: user.id,
                         name: user.name,
                         avatarURL: user.avatarURL.absoluteString,
                         cookies: cookies.map(SavedCookie.init))
        )
    }

    /// Swaps the cookie jar for another saved member's. Signing out first would invalidate the
    /// session on the server, so switching never goes through the sign-out endpoint.
    public func switchAccount(to id: Int) async throws {
        guard id != user?.id else { return }
        guard let saved = AccountVault.shared.account(id: id) else {
            throw SiteError.message("这个账号还没有保存，请先登录一次。")
        }
        let cookies = saved.cookies.compactMap(\.httpCookie)
        guard !cookies.isEmpty else { throw SiteError.message("账号凭据不完整，请重新登录。") }

        await rememberCurrentAccount()
        resetSession()
        await website.replaceSiteCookies(cookies)
        let snapshot = try await website.bootstrap(force: true)
        observe(snapshot, expectedRevision: revision)
        guard snapshot.user?.id == id else {
            throw SiteError.message("切换失败，这个账号可能需要重新登录。")
        }
        await rememberCurrentAccount()
    }

    /// Leaves the current session behind locally so another member can sign in. The current
    /// account's cookies are saved first, so it stays available in the switch list.
    public func prepareForAddingAccount() async {
        await rememberCurrentAccount()
        await website.clearSiteCookies()
        resetSession()
        _ = try? await website.bootstrap(force: true)
    }
}
