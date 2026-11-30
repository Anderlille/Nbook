import Foundation
import NodeSeekCore

extension AccountSession {
    /// The two preferences the attendance screen writes.
    public enum AutoSignIn {
        public static let enabled = "attendance.autoEnabled"
        public static let random = "attendance.autoRandom"
    }

    /// Signs in for the day when the reader asked for it and has not signed in yet.
    ///
    /// iOS does not let an app wake itself at midnight, so this runs when the app comes to the
    /// foreground: the first launch after midnight signs in, and later launches that day see
    /// `gain` already set and do nothing.
    public func autoSignInIfNeeded() async {
        guard isLoggedIn, let user else { return }
        guard UserDefaults.standard.bool(forKey: AutoSignIn.enabled) else { return }
        // Once a day, not once a launch: the app may stay open across midnight.
        let today = Self.dayStamp()
        guard lastAutoSignInDay != today else { return }
        do {
            let board: AttendanceBoard = try await website.account(.attendance(1), userID: user.id)
            guard board.gain == nil else {
                lastAutoSignInDay = today
                return
            }
            let response = try await website.update(.attend(random: UserDefaults.standard.bool(forKey: AutoSignIn.random)),
                                                    userID: user.id)
            lastAutoSignInDay = today
            updateCoins(response.current)
            await refresh(force: true)
        } catch {
            // Left unset so the next visit to the foreground can try again.
        }
    }

    private static func dayStamp(_ date: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
