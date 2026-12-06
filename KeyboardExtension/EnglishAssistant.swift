// EnglishAssistant.swift
// English word suggestions and auto-correction, using Apple's built-in spell checker
// (UITextChecker, works offline). Words in your Contacts and Text Replacements are never "corrected".

import UIKit

final class EnglishAssistant {
    private let checker = UITextChecker()
    private let language = "en_US"
    private var knownWords: Set<String> = []

    /// Loads names from Contacts and the user's Text Replacements, so they are never auto-corrected.
    func load(from controller: UIInputViewController) {
        controller.requestSupplementaryLexicon { [weak self] lexicon in
            let words = lexicon.entries.flatMap { [$0.documentText, $0.userInput] }
            DispatchQueue.main.async { self?.knownWords = Set(words.map { $0.lowercased() }) }
        }
    }

    /// The word being typed: the letters right before the cursor.
    static func currentWord(in context: String) -> String {
        var word = ""
        for ch in context.reversed() {
            if ch.isLetter || ch == "'" || ch == "’" { word.insert(ch, at: word.startIndex) } else { break }
        }
        return word
    }

    private func isMisspelled(_ word: String) -> Bool {
        let range = NSRange(location: 0, length: (word as NSString).length)
        let found = checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: language)
        return found.location != NSNotFound
    }

    /// The correction to apply when space is pressed, or nil to leave the word alone.
    func autocorrection(for word: String) -> String? {
        guard word.count >= 2,
              !knownWords.contains(word.lowercased()),
              !UITextChecker.hasLearnedWord(word),
              word == word.lowercased() || word == word.lowercased().capitalized,   // skip ALL-CAPS / mIxEd
              isMisspelled(word) else { return nil }
        let range = NSRange(location: 0, length: (word as NSString).length)
        guard let guess = checker.guesses(forWordRange: range, in: word, language: language)?.first,
              guess.lowercased() != word.lowercased() else { return nil }
        return word.first?.isUppercase == true ? guess.prefix(1).uppercased() + guess.dropFirst() : guess
    }

    /// Up to 3 suggestions for the bar, like iPhone: what you typed, a correction, completions.
    func suggestions(for word: String) -> [String] {
        guard !word.isEmpty else { return [] }
        let range = NSRange(location: 0, length: (word as NSString).length)
        var items: [String] = []
        if isMisspelled(word), let guesses = checker.guesses(forWordRange: range, in: word, language: language) {
            items += guesses.prefix(2)
        }
        if let completions = checker.completions(forPartialWordRange: range, in: word, language: language) {
            items += completions.prefix(3)
        }
        let capitalized = word.first?.isUppercase == true
        var seen = Set<String>([word.lowercased()])
        var result: [String] = []
        for item in items {
            let shaped = capitalized ? item.prefix(1).uppercased() + item.dropFirst() : item
            if seen.insert(shaped.lowercased()).inserted { result.append(shaped) }
            if result.count == 2 { break }
        }
        return ["\u{201C}\(word)\u{201D}"] + result      // first chip keeps exactly what you typed
    }

    /// Learns a word the user chose to keep, so it stops being corrected.
    func learn(_ word: String) {
        if !UITextChecker.hasLearnedWord(word) { UITextChecker.learnWord(word) }
    }
}
