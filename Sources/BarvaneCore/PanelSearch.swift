import Foundation
import Synchronization

/// Filters the panel by what the user types: case, accents and width are ignored, and
/// better matches come first.
package enum PanelSearch {

    /// Indices into `titles` that match `query`, best first; ties keep the panel's order.
    /// An empty query matches everything in order.
    ///
    /// Ranking: the title starts with the query, then a word starts with it, then the
    /// initials do ("im" for "iStat Menus"), then it appears anywhere. A query of several
    /// words matches a title that contains every one of them. Last come names in another script
    /// that match by their sound ("shengyin" and "sy" for 聲音, "zvuk" for Звук).
    package static func matches(_ query: String, in titles: [String]) -> [Int] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return Array(titles.indices) }
        let tokens = needle.split(separator: " ").map(String.init)
        let scored = titles.enumerated().compactMap { index, title -> (score: Int, index: Int)? in
            let plain = score(normalize(title), needle: needle, tokens: tokens)
            return (plain ?? latinScore(title, needle: needle, tokens: tokens)).map { ($0, index) }
        }
        return scored.sorted { ($0.score, $0.index) < ($1.score, $1.index) }.map(\.index)
    }

    /// The rest of `title` after `query`, when the title starts with what was typed: the
    /// search field shows it in grey after the caret, so the selected icon has a name.
    /// Matched the way `matches` matches (case, accents, width and runs of spaces are
    /// ignored); the rest keeps the title's own spelling. Nil when the title doesn't start
    /// with the query, or nothing of it is left.
    package static func completion(of query: String, in title: String) -> String? {
        var typed = query.drop { $0.isWhitespace }
        var rest = title.drop { $0.isWhitespace }
        guard !typed.isEmpty else { return nil }
        while let next = typed.first {
            if next.isWhitespace {
                guard rest.first?.isWhitespace == true else { return nil }
                typed = typed.drop { $0.isWhitespace }
                rest = rest.drop { $0.isWhitespace }
            } else {
                guard let letter = rest.first, fold(letter) == fold(next) else { return nil }
                typed = typed.dropFirst()
                rest = rest.dropFirst()
            }
        }
        return rest.isEmpty ? nil : String(rest)
    }

    private static func fold(_ character: Character) -> String {
        String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func latinScore(_ title: String, needle: String, tokens: [String]) -> Int? {
        // Only Latin letters typed for a name that has others.
        guard needle.allSatisfy({ $0.isASCII }), title.contains(where: { $0.isLetter && !$0.isASCII }) else {
            return nil
        }
        let joined = needle.filter { $0 != " " }
        return latinNames(title).compactMap { latin -> Int? in
            if let score = score(latin, needle: needle, tokens: tokens) { return score + 4 }
            // Typed without the spaces between the syllables.
            return latin.filter { $0 != " " }.contains(joined) ? 8 : nil
        }.min()
    }

    private static let latinCache = Mutex<[String: [String]]>([:])

    /// How a name sounds. By words, since many Chinese characters have several readings (音樂 is
    /// "yinyue", not "yinle"), and by single characters, for the initials.
    private static func latinNames(_ title: String) -> [String] {
        if let known = latinCache.withLock({ $0[title] }) { return known }
        var languages = ["zh-Hant", "zh-Hans"]
        let isKana = { (scalar: Unicode.Scalar) in (0x3040...0x30FF).contains(scalar.value) }
        if title.unicodeScalars.contains(where: isKana)
            || Locale.preferredLanguages.contains(where: { $0.hasPrefix("ja") })
        {
            languages.append("ja")
        }
        var names = languages.map { normalize(words(of: title, language: $0)) }
        if let single = title.applyingTransform(.toLatin, reverse: false) { names.append(normalize(single)) }
        let result = Array(Set(names))
        latinCache.withLock {
            if $0.count > 500 { $0 = [:] }
            $0[title] = result
        }
        return result
    }

    private static func words(of title: String, language: String) -> String {
        let text = title as CFString
        let all = CFRange(location: 0, length: CFStringGetLength(text))
        guard
            let tokenizer = CFStringTokenizerCreate(
                nil, text, all, kCFStringTokenizerUnitWordBoundary, Locale(identifier: language) as CFLocale)
        else { return title }
        var words: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer, kCFStringTokenizerAttributeLatinTranscription)
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            words.append(
                latin as? String
                    ?? (title as NSString).substring(with: NSRange(location: range.location, length: range.length)))
        }
        return words.joined(separator: " ")
    }

    private static func score(_ title: String, needle: String, tokens: [String]) -> Int? {
        if title.hasPrefix(needle) { return 0 }
        let words = title.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if tokens.count == 1, words.contains(where: { $0.hasPrefix(needle) }) { return 1 }
        if tokens.count == 1, String(words.compactMap(\.first)).hasPrefix(needle), needle.count > 1 { return 2 }
        if tokens.allSatisfy({ title.contains($0) }) { return 3 }
        return nil
    }
}
