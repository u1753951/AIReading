import Foundation
import NaturalLanguage

enum LocalDigest {
    // Copy contiguous source text, never infer what appears in a video.
    static func sentences(_ item: Story, preferences: Preferences) -> [String] {
        guard !item.indexOnly, item.excerpt.count > 65 else { return [] }
        let text = item.excerpt
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var candidates = [(position: Int, line: String, score: Int)]()
        var seen = Set<String>()
        let keywords = preferences.topics.flatMap(\.terms)
        let title = item.title.lowercased()
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let line = String(text[range]).trimmed
            let normalized = line.lowercased()
            guard line.count >= 12, line.count <= 260, !title.contains(normalized),
                  !normalized.contains("http"), !normalized.contains("赞助"),
                  seen.insert(normalized).inserted else { return true }
            let matches = keywords.filter { normalized.contains($0) }
            let points = matches.count * 3 + matches.filter { title.contains($0) }.count
            candidates.append((candidates.count, line, points))
            return true
        }
        guard candidates.count > 1 else { return [] }
        let best = candidates.sorted {
            $0.score == $1.score ? $0.position < $1.position : $0.score > $1.score
        }.prefix(candidates.count > 3 ? 2 : 1)
        return best.sorted { $0.position < $1.position }.map(\.line)
    }
}
