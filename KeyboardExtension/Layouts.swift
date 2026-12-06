// Layouts.swift
// Every key on every page lives here. To move or change a key, edit only this file.
// The Burmese pages follow your iPhone screenshots. If a key is in the wrong place, swap the strings.

import CoreGraphics

enum KeyKind: Equatable {
    case char(String)
    case shift
    case delete
    case toNumbers      // 123 / ၁၂၃
    case toLetters      // ABC / က
    case toSymbols      // #+=
    case space
    case returnKey
    case language       // EN ⇄ မြန်မာ
    case emoji          // 😊 emoji keyboard
}

struct Key {
    let kind: KeyKind
    let label: String
    /// Width in "letter units". 0 = stretch to fill the leftover space in the row.
    let width: CGFloat

    static func c(_ text: String) -> Key { Key(kind: .char(text), label: displayLabel(text), width: 1) }

    /// Burmese vowel signs and marks are shown on a dotted circle (◌ိ) like the iPhone keyboard.
    static func displayLabel(_ text: String) -> String {
        guard let scalar = text.unicodeScalars.first else { return text }
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: return "\u{25CC}" + text
        default: return text
        }
    }
}

enum Language: String { case english, burmese }
enum Page { case letters, shifted, numbers, symbols }

enum Layouts {
    /// Letters per full row, used to size one "letter unit".
    static func unitsPerRow(_ language: Language) -> CGFloat {
        language == .english ? 10 : 11
    }

    static func rows(language: Language, page: Page) -> [[Key]] {
        switch (language, page) {
        case (.english, .letters): return english(upper: false)
        case (.english, .shifted): return english(upper: true)
        case (.burmese, .letters): return burmese(base)
        case (.burmese, .shifted): return burmese(shifted)
        case (_, .numbers): return numbers(language)
        case (_, .symbols): return symbols(language)
        }
    }

    // MARK: English

    private static func english(upper: Bool) -> [[Key]] {
        let r1 = "qwertyuiop", r2 = "asdfghjkl", r3 = "zxcvbnm"
        func keys(_ s: String) -> [Key] { s.map { .c(upper ? String($0).uppercased() : String($0)) } }
        return [
            keys(r1),
            keys(r2),
            [Key(kind: .shift, label: "", width: 0)] + keys(r3) + [Key(kind: .delete, label: "", width: 0)],
            bottomRow(.english, modeKey: Key(kind: .toNumbers, label: "123", width: 2.2)),
        ]
    }

    // MARK: Burmese (matches the standard iPhone Burmese layout)

    private static let base: [[String]] = [
        ["ဆ", "တ", "န", "မ", "အ", "ပ", "က", "င", "သ", "စ", "ဟ"],
        ["ေ", "ျ", "ိ", "်", "ါ", "့", "ြ", "ု", "ူ", "း", "ရ"],
        ["ဖ", "ထ", "ခ", "လ", "ဘ", "ည", "ာ", "ဋ", "ဍ"],
    ]

    private static let shifted: [[String]] = [
        ["ဈ", "ဝ", "ဣ", "ဩ", "ဤ", "ဪ", "ဥ", "င်္", "ဿ", "ဏ", "ဧ"],   // င်္ = kinzi
        ["ဗ", "ှ", "ီ", "္", "ွ", "ံ", "ဲ", "ဒ", "ဓ", "ဂ", "ဎ"],
        ["ဇ", "ဌ", "ဃ", "ဠ", "ယ", "ဉ", "ဦ", "၍", "၏"],
    ]

    private static func burmese(_ grid: [[String]]) -> [[Key]] {
        [
            grid[0].map(Key.c),
            grid[1].map(Key.c),
            [Key(kind: .shift, label: "", width: 0)] + grid[2].map(Key.c) + [Key(kind: .delete, label: "", width: 0)],
            bottomRow(.burmese, modeKey: Key(kind: .toNumbers, label: "၁၂၃", width: 2.2)),
        ]
    }

    // MARK: Numbers & symbols

    private static func numbers(_ language: Language) -> [[Key]] {
        let digits = language == .burmese
            ? ["၁", "၂", "၃", "၄", "၅", "၆", "၇", "၈", "၉", "၀"]
            : ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
        let punctuation = language == .burmese
            ? ["၊", "။", "၌", "၎င်း", ".", "'"]
            : [".", ",", "?", "!", "'"]
        return [
            digits.map(Key.c),
            ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""].map(Key.c),
            [Key(kind: .toSymbols, label: "#+=", width: 0)] + punctuation.map(wide) + [Key(kind: .delete, label: "", width: 0)],
            bottomRow(language, modeKey: Key(kind: .toLetters, label: language == .burmese ? "က" : "ABC", width: 2.2)),
        ]
    }

    private static func symbols(_ language: Language) -> [[Key]] {
        let punctuation = language == .burmese
            ? ["၊", "။", "?", "!", ".", "'"]
            : [".", ",", "?", "!", "'"]
        return [
            ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map(Key.c),
            ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"].map(Key.c),
            [Key(kind: .toNumbers, label: language == .burmese ? "၁၂၃" : "123", width: 0)] + punctuation.map(wide) + [Key(kind: .delete, label: "", width: 0)],
            bottomRow(language, modeKey: Key(kind: .toLetters, label: language == .burmese ? "က" : "ABC", width: 2.2)),
        ]
    }

    /// Punctuation keys on the 3rd row of the number pages are a little wider, like on iPhone.
    private static func wide(_ text: String) -> Key { Key(kind: .char(text), label: text, width: 1.35) }

    // MARK: Bottom row

    /// Like iPhone: [123] [😊] [space] [return]. Switch English ⇄ မြန်မာ with iPhone's own 🌐 key.
    private static func bottomRow(_ language: Language, modeKey: Key) -> [Key] {
        [
            Key(kind: modeKey.kind, label: modeKey.label, width: 1.6),
            Key(kind: .emoji, label: "", width: 1.3),
            Key(kind: .space, label: language == .english ? "space" : "", width: 0),
            Key(kind: .returnKey, label: "", width: 2.4),
        ]
    }
}
