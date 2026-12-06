// SwipeDecoder.swift
// Slide-to-type for English: you drag across the letters, this finds the word.
//
// How it works (simple and fast, no internet):
//   • The path gives the keys your finger passed over, in order (e.g. h e r t y u i k l o).
//   • A word fits when it starts on the first key, ends on the last key, and all its letters
//     appear along the path in the same order (h-e-l-l-o fits the path above).
//   • Fitting words are ranked by how common they are, and by how well their length matches the path.
//   • Words you type or pick get a boost next time.

import Foundation

final class SwipeDecoder {
    static let shared = SwipeDecoder()

    private var wordsByFirst: [Character: [(word: String, rank: Int)]] = [:]
    private var loaded = false
    private let defaults = UserDefaults(suiteName: Config.appGroup)

    private init() {}

    /// Loads the word list once, in the background (≈20,000 words, takes a few milliseconds).
    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        DispatchQueue.global(qos: .userInitiated).async {
            guard let url = Bundle.main.url(forResource: "words_en", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            var index: [Character: [(String, Int)]] = [:]
            for (rank, line) in text.split(separator: "\n").enumerated() {
                let word = String(line)
                guard let first = word.first else { continue }
                index[first, default: []].append((word, rank))
            }
            DispatchQueue.main.async { self.wordsByFirst = index }
        }
    }

    /// `keys` = the letters the finger passed over, in order (repeats already removed).
    /// Returns up to `limit` words, best first.
    func decode(keys: [Character], limit: Int = 4) -> [String] {
        guard let first = keys.first, let last = keys.last, keys.count >= 2,
              let candidates = wordsByFirst[first] else { return [] }
        let boosts = defaults?.dictionary(forKey: "swipe.boost") as? [String: Int] ?? [:]

        var scored: [(word: String, score: Double)] = []
        for (word, rank) in candidates {
            guard word.count >= 2, word.last == last else { continue }
            guard Self.fits(word, along: keys) else { continue }
            // Common words first; the path should be about as long as a perfect swipe of the word.
            var score = log(Double(rank) + 10)
            score += Double(abs(keys.count - Self.idealPathLength(word))) * 0.5
            score -= Double(boosts[word] ?? 0) * 1.5
            scored.append((word, score))
        }
        return scored.sorted { $0.score < $1.score }.prefix(limit).map(\.word)
    }

    /// Remember a picked word, so it ranks higher next time.
    func boost(_ word: String) {
        var boosts = defaults?.dictionary(forKey: "swipe.boost") as? [String: Int] ?? [:]
        boosts[word.lowercased(), default: 0] += 1
        if boosts.count > 500 { boosts = boosts.filter { $0.value > 1 } }   // keep it small
        defaults?.set(boosts, forKey: "swipe.boost")
    }

    // QWERTY key centres (column, row) — used to know how many keys a perfect swipe crosses.
    private static let rows: [[Character]] = [Array("qwertyuiop"), Array("asdfghjkl"), Array("zxcvbnm")]
    private static let rowOffset: [Double] = [0, 0.5, 1.5]
    private static let keyPosition: [Character: (x: Double, y: Double)] = {
        var map: [Character: (Double, Double)] = [:]
        for (r, row) in rows.enumerated() {
            for (i, c) in row.enumerated() { map[c] = (rowOffset[r] + Double(i), Double(r)) }
        }
        return map
    }()

    /// Number of different keys a straight-line swipe of `word` passes over.
    private static func idealPathLength(_ word: String) -> Int {
        let points = word.compactMap { keyPosition[$0] }
        guard let first = points.first else { return 0 }
        var count = 0
        var last: Character?
        for (a, b) in zip(points, points.dropFirst() + [points.last ?? first]) {
            for step in 0..<10 {
                let t = Double(step) / 10
                let x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                let r = min(2, max(0, Int(y.rounded())))
                let i = min(rows[r].count - 1, max(0, Int((x - rowOffset[r]).rounded())))
                let c = rows[r][i]
                if c != last { count += 1; last = c }
            }
        }
        return count
    }

    /// "hello" → "helo" (a double letter is one key on the path).
    private static func withoutDoubles(_ word: String) -> [Character] {
        var out: [Character] = []
        for c in word where c != out.last { out.append(c) }
        return out
    }

    /// Do the word's letters appear along the path, in order?
    private static func fits(_ word: String, along keys: [Character]) -> Bool {
        var i = keys.startIndex
        for c in withoutDoubles(word) {
            while i < keys.endIndex, keys[i] != c { i += 1 }
            if i == keys.endIndex { return false }
            i += 1
        }
        return true
    }
}
