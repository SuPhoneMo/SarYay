// BurmeseSuggester.swift
// Instant, offline Burmese word suggestions from a small built-in word list,
// ranked by the words you pick most. Gemini suggestions are added on top by the controller.
//
// Burmese has no spaces between words, so "the word being typed" is found by checking
// which ending of the text before the cursor is the start of a known word.
// All matching works on Unicode code points (not Swift Characters), because
// a partial syllable like "က" and the full "ကျ" are grouped differently as Characters.

import Foundation

struct Suggestion: Equatable {
    /// Shown on the bar.
    let display: String
    /// Exactly what gets inserted after the cursor.
    let insert: String
}

final class BurmeseSuggester {
    private let defaults = UserDefaults(suiteName: Config.appGroup) ?? .standard
    private let usageKey = "suggest.usage"
    private let maxFragment = 10

    /// Add your own common words here (brand names, product names, people...).
    private let words: [String] = [
        "မင်္ဂလာပါ", "ကျေးဇူးတင်ပါတယ်", "ကျေးဇူးပါ", "ဟုတ်ကဲ့", "ဟုတ်တယ်", "မဟုတ်ဘူး", "ရပါတယ်", "ရတယ်", "မရဘူး",
        "နေကောင်းလား", "နေကောင်းပါတယ်", "စားပြီးပြီလား", "ဘာလုပ်နေလဲ", "ဘယ်မှာလဲ", "ဘယ်လောက်လဲ", "ဘယ်လိုလဲ",
        "ဘာလဲ", "ဘာကြောင့်လဲ", "ဘယ်အချိန်လဲ", "ဒီနေ့", "မနက်ဖြန်", "မနေ့က", "အခု", "နောက်မှ", "အရမ်း",
        "ကောင်းတယ်", "ကောင်းပါတယ်", "လှတယ်", "ချစ်တယ်", "သိတယ်", "မသိဘူး", "နားလည်တယ်", "နားမလည်ဘူး",
        "လုပ်မယ်", "လာမယ်", "သွားမယ်", "ပြောမယ်", "ပို့ပေးမယ်", "ပို့ပေးပါ", "စောင့်ပါ", "ခဏစောင့်ပါ",
        "ဆက်သွယ်ပေးပါ", "အော်ဒါတင်", "ပစ္စည်း", "ဈေးနှုန်း", "ငွေလွှဲပြီးပါပြီ", "ပို့ဆောင်ခ", "လိပ်စာ",
        "ဖုန်းနံပါတ်", "အချိန်", "နေရာ", "ကုမ္ပဏီ", "ဝန်ထမ်း", "အလုပ်", "အစည်းအဝေး", "စာအုပ်", "စာဖတ်",
        "စာရေး", "သင်ခန်းစာ", "ဗီဒီယို", "ဓာတ်ပုံ", "အကြောင်းကြားပါ", "အဆင်ပြေလား", "အဆင်ပြေပါတယ်",
        "စိတ်မပူပါနဲ့", "တောင်းပန်ပါတယ်", "ဝမ်းသာပါတယ်", "ကြိုဆိုပါတယ်", "မေမေ", "ဖေဖေ", "အစ်မ", "ညီမ",
        "အစ်ကို", "သူငယ်ချင်း", "ကျွန်မ", "ကျွန်တော်", "ကျွန်မတို့", "သူတို့", "ဒါပေမဲ့", "ဒါကြောင့်",
        "ပြီးတော့", "ဆိုရင်", "ဖြစ်ပါတယ်", "ဖြစ်တယ်", "ရှိပါတယ်", "ရှိတယ်", "မရှိဘူး", "လိုချင်တယ်",
        "ကြိုက်တယ်", "မကြိုက်ဘူး", "အတူတူ", "အမြဲတမ်း", "တစ်ခါတလေ", "ချက်ချင်း", "မြန်မြန်", "ဖြည်းဖြည်း",
        "ကျန်းမာရေး", "အလှအပ", "အသားအရေ", "ထုတ်ကုန်", "မြန်မာ", "ရန်ကုန်", "မန္တလေး", "ထိုင်း", "အမေရိကန်",
        "စိတ်ပညာ", "ဒဿနိက", "ကိုယ့်ကိုယ်ကိုယ်", "ဆက်ဆံရေး", "ခံစားချက်", "အတွေးအခေါ်",
    ]

    private lazy var wordScalars: [(word: String, scalars: [Unicode.Scalar])] =
        words.map { ($0, Array($0.unicodeScalars)) }

    /// Suggestions for the text right before the cursor.
    func suggestions(before context: String, limit: Int = 3) -> [Suggestion] {
        let run = trailingMyanmarRun(context)
        guard !run.isEmpty else { return [] }
        let usage = defaults.dictionary(forKey: usageKey) as? [String: Int] ?? [:]

        // Try the longest ending first: it is the most specific match.
        for length in stride(from: min(maxFragment, run.count), through: 1, by: -1) {
            let fragment = Array(run.suffix(length))
            let matches = wordScalars
                .filter { $0.scalars.count > fragment.count && $0.scalars.starts(with: fragment) }
                .sorted {
                    let a = usage[$0.word, default: 0], b = usage[$1.word, default: 0]
                    return a != b ? a > b : $0.scalars.count < $1.scalars.count
                }
                .prefix(limit)
            if !matches.isEmpty {
                return matches.map { match in
                    let rest = String(String.UnicodeScalarView(match.scalars.dropFirst(fragment.count)))
                    return Suggestion(display: match.word, insert: rest)
                }
            }
        }
        return []
    }

    /// Call when a suggestion is picked, so it ranks higher next time.
    func recordUse(of word: String) {
        var usage = defaults.dictionary(forKey: usageKey) as? [String: Int] ?? [:]
        usage[word, default: 0] += 1
        defaults.set(usage, forKey: usageKey)
    }

    /// True when the text before the cursor ends in Burmese script.
    static func endsInMyanmar(_ text: String) -> Bool {
        guard let last = text.unicodeScalars.last else { return false }
        return (0x1000...0x109F).contains(last.value)
    }

    private func trailingMyanmarRun(_ text: String) -> [Unicode.Scalar] {
        var run: [Unicode.Scalar] = []
        for scalar in text.unicodeScalars.reversed() {
            guard (0x1000...0x1049).contains(scalar.value) || (0x1050...0x109F).contains(scalar.value) else { break }
            run.insert(scalar, at: 0)
        }
        return run
    }
}
