import Foundation
import NaturalLanguage

/// Turns what the reader typed into the words the search will look up.
///
/// The site matches whatever is in `q` as one string, so a query of several words only finds
/// something when each word is looked up on its own.
enum SearchQuery {
    /// At most three words: every extra word is another lookup, and the intersection shrinks fast.
    private static let limit = 3

    static func terms(_ query: String) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let spaced = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        if spaced.count > 1 { return Array(deduplicated(spaced).prefix(limit)) }

        // One run of text: split Chinese written without spaces, so 搬瓦工回程 still finds 搬瓦工.
        let segmented = deduplicated(segment(trimmed))
        return segmented.count > 1 ? Array(segmented.prefix(limit)) : [trimmed]
    }

    private static func segment(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var words: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let word = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            // One-character pieces are too weak to intersect on.
            if word.count >= 2 { words.append(word) }
            return true
        }
        return words
    }

    private static func deduplicated(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        return terms.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
