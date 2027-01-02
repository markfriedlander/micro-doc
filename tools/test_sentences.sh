#!/bin/bash
# How every card splits into sentences (app/Shared/Sentences.swift), on the Mac, in seconds. Fails if a known case
# breaks; then lists the pieces that still look wrong. Usage: bash tools/test_sentences.sh [cards.json]
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"; D="$(mktemp -d)"; trap 'rm -rf "$D"' EXIT
cat > "$D/main.swift" <<'S'
import Foundation
func s(_ t: String) -> [String] { Sentences.split(t).map { String(t[$0]) } }
let known: [(String, Int)] = [
  ("His colleague J. P. Koch compared the results. They agreed.", 2), ("It spent two weeks at No. 1. Then it fell.", 2),
  ("Would he tell her? No. Not unless she asked.", 3), ("“What do they call you?” he asks. She tells him.", 2),
  ("The U.S. Constitution was signed in 1787. It split them.", 2), ("“Mr. Mankiewicz, this is Eve.” She smiles.", 2),
  ("F. Scott Fitzgerald wrote it (1913–1927). Proust’s À la recherche du temps perdu came first.", 2),
  ("He died alone.\n\nOne is for John.", 2), ("They met at 9 p.m. in Paris. It rained.", 2), ("It is 4:17 p.m. EDT. Armstrong waits.", 2)]
var bad = 0
for (t, n) in known where s(t).count != n { bad += 1; print("WRONG, wanted \(n):", s(t)) }
let d = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
var n = 0, odd: [String] = [], longest = ("", 0)
func look(_ id: String, _ raw: String?) {
    guard let raw else { return }
    let t = (try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))).map { String($0.characters) } ?? raw
    let ps = s(t); n += ps.count
    for p in ps {
        if p.count > longest.1 { longest = (id, p.count) }
        if p.count < 5 || p.range(of: #"\b[A-Z][a-z]{0,2}\.$"#, options: .regularExpression) != nil { odd.append("\(id): \(p.suffix(70))") }
    }
}
for c in d["cards"] as! [[String: Any]] {
    let id = c["id"] as! String
    for k in ["headline", "turn", "body", "closing", "meaning"] { look(id, c[k] as? String) }
    for b in c["story"] as? [[String: Any]] ?? [] { look(id, b["text"] as? String) }
}
print("\(n) sentences; longest \(longest.1) characters (\(longest.0)); \(odd.count) to look at"); odd.forEach { print("  " + $0) }
exit(bad == 0 ? 0 : 1)
S
swiftc -O "$D/main.swift" "$REPO/app/Shared/Sentences.swift" -o "$D/t"
"$D/t" "${1:-$REPO/app/MicroDoc/Library/cards.json}"
