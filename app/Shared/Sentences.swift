//  Sentences.swift — a page's words as the sentences a voice speaks and the page lights up, one at a time.
//  Checked over the whole library on the Mac with tools/test_sentences.sh.

import Foundation

// ==== LEGO START: 48 Sentences (What Is Spoken and Lit, One at a Time) ====

enum Sentences {
    /// Apple's own splitting stops at "J. S. Bach", "No. 1" and "“Life!” he cries": those pieces are joined
    /// again. When in doubt they stay together: two sentences lit as one is hardly seen, a pause inside a name is heard.
    static func split(_ text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, r, _, _ in
            let r = trimmed(r, in: text)
            guard !r.isEmpty else { return }
            if let last = found.last, !text[last.upperBound..<r.lowerBound].contains(where: \.isNewline), goesOn(text[last], text[r]) {
                found[found.count - 1] = last.lowerBound..<r.upperBound
            } else { found.append(r) }
        }
        return found
    }

    private static func trimmed(_ r: Range<String.Index>, in text: String) -> Range<String.Index> {
        var a = r.lowerBound, b = r.upperBound
        while a < b, text[a].isWhitespace { a = text.index(after: a) }
        while a < b, text[text.index(before: b)].isWhitespace { b = text.index(before: b) }
        return a..<b
    }

    private static let titles: Set<Substring> = ["Mr", "Mrs", "Ms", "Dr", "St", "Ste", "Mt", "Ft", "Lt", "Col", "Gen", "Maj", "Capt", "Cmdr", "Sgt", "Prof", "Rev",
                                                 "Hon", "Gov", "Sen", "Rep", "Fr", "Messrs", "Mme", "Mlle", "vs", "v", "c", "ca", "approx", "e.g", "i.e", "cf", "Vol", "Op", "Fig"]
    private static let numbered: Set<Substring> = ["No", "Nos", "no", "nos", "p", "pp", "Ch", "ch", "Art", "Sec"]

    private static func goesOn(_ a: Substring, _ b: Substring) -> Bool {
        guard let next = b.first(where: { $0.isLetter || $0.isNumber }) else { return true }        // a stray mark
        if next.isLowercase { return true }                                                         // “Who is it?” he asks.
        guard a.last == "." else { return false }
        let word = a.dropLast().drop { "“‘\"'(*[".contains($0) }
            .split(whereSeparator: { $0.isWhitespace || "“‘\"'(*[—–".contains($0) }).last ?? ""
        if titles.contains(word) { return true }
        if numbered.contains(word) { return next.isNumber }
        if word == "a.m" || word == "p.m" { return ["EDT", "EST", "GMT", "UTC", "PDT", "PST", "CDT", "CST", "BST", "CET"].contains { b.hasPrefix($0) } }
        return word.split(separator: ".").allSatisfy { $0.count == 1 && $0.first!.isUppercase } && !word.isEmpty    // J. or U.S.
    }
}
// ==== LEGO END: 48 Sentences (What Is Spoken and Lit, One at a Time) ====
