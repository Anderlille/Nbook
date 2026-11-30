import Foundation
import NodeSeekCore

extension AccountSession {
    /// The two preferences the attendance screen writes.
    public enum AutoSignIn {
        public static let enabled = "attendance.autoEnabled"
        public static let random = "attendance.autoRandom"
    }

    /// Signs in for the day and returns the reward, or nil when there was nothing to do.
    ///
    /// iOS does not let an app wake itself at midnight, so this runs when the app comes to the
    /// foreground: the first launch after midnight signs in, and later launches that day see
    /// `gain` already set and do nothing.
    @discardableResult
    public func autoSignInIfNeeded() async -> Int? {
        guard isLoggedIn, let user else { return nil }
        guard UserDefaults.standard.bool(forKey: AutoSignIn.enabled) else { return nil }
        // Once a day, not once a launch: the app may stay open across midnight.
        let today = Self.dayStamp()
        guard lastAutoSignInDay != today else { return nil }
        do {
            let board: AttendanceBoard = try await website.account(.attendance(1), userID: user.id)
            guard board.gain == nil else {
                lastAutoSignInDay = today
                return nil
            }
            _ = try await website.update(.attend(random: UserDefaults.standard.bool(forKey: AutoSignIn.random)),
                                         userID: user.id)
            lastAutoSignInDay = today
            // The sign-in reply carries the new balance, not the reward, so read the board again.
            let signed: AttendanceBoard = try await website.account(.attendance(1), userID: user.id, force: true)
            await refresh(force: true)
            return signed.gain
        } catch {
            // Left unset so the next visit to the foreground can try again.
            return nil
        }
    }

    private static func dayStamp(_ date: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }
}
