//  WatchCard.swift — a card as the Watch has it. The built-in ones are made by tools/build_library.py; those of the
//  packs you added come from the phone (WatchLink.swift). After that they are all alike.

import Foundation

// ==== LEGO START: 59 Watch Card (What Travels to the Wrist) ====

struct WatchCard: Codable, Identifiable, Equatable {
    struct Beat: Codable, Equatable { let label: String?; let text: String }
    let id, title, category, headline, body: String
    let turn: String?, story: [Beat]?, meaning, closing: String?
    /// The drawing as its own words, and its description. A card without one opens on its headline.
    let svg, art: String?

    /// A caption that stands alone under its drawing is set beside it, so that the Watch can make it large enough to
    /// read: the drawing without it, and the caption.
    static func apart(_ svg: String) -> (drawing: String, caption: String?) {
        func find(_ p: String, _ s: String) -> [[String]] {
            (try? NSRegularExpression(pattern: p))?.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in
                (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
            } ?? []
        }
        let words = find(#"<text[^>]*>[^<]*</text>"#, svg)
        guard words.count == 1, let w = words.first?[0], w.contains(#"text-anchor="middle""#),
              let box = find(#"viewBox="([^"]+)""#, svg).first?[1].split(whereSeparator: { $0 == " " || $0 == "," }).compactMap({ Double($0) }), box.count == 4 else { return (svg, nil) }
        var at: [String: Double] = [:]
        for m in find(#"\b(x|y)="(-?[\d.]+)""#, w) { at[m[1]] = Double(m[2]) }
        guard at["y", default: 0] > box[1] + box[3] * 0.7, abs(at["x", default: 0] - box[0] - box[2] / 2) <= box[2] * 0.06 else { return (svg, nil) }
        let caption = w.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).replacingOccurrences(of: "&amp;", with: "&")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (svg.replacingOccurrences(of: w, with: ""), caption)
    }
}

// ==== LEGO END: 59 Watch Card (What Travels to the Wrist) ====
