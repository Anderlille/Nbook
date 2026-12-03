import Foundation
import NodeSeekClient

/// Remembers each member's level so a badge appears at once on every later visit.
///
/// The level is not part of a post, so each badge used to fetch it after the row appeared — a
/// second of empty space per poster. Keeping the answers makes revisits immediate, and asking once
/// per member means several rows naming the same person share one request.
@MainActor
final class LevelStore {
    static let shared = LevelStore()

    private var levels: [Int: Int] = [:]
    private var inFlight: [Int: Task<Int?, Never>] = [:]

    func cached(_ uid: Int) -> Int? { levels[uid] }

    func level(for uid: Int, using website: SiteDataStore) async -> Int? {
        if let known = levels[uid] { return known }
        if let running = inFlight[uid] { return await running.value }

        let task = Task { @MainActor in
            await website.userInfo(id: uid)?.rank
        }
        inFlight[uid] = task
        let value = await task.value
        inFlight[uid] = nil
        if let value { levels[uid] = value }
        return value
    }
}
