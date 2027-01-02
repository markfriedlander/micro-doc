// The line between phone and Watch, with a pretend phone and a pretend Watch: bash tools/test_watchmarks.sh [runs]
// Letters come late, twice, out of order or never; either side is closed or set up anew at any moment.
import Foundation

struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
func check(_ ok: Bool, _ what: String, _ run: Int) { if !ok { print("NOT RIGHT: \(what), run \(run)"); exit(1) } }

let runs = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1])! : 20_000
let ids = (1...6).map { "MD\($0)" }
var carried = 0, renewed = 0
for run in 0..<runs {
    var d = Dice(s: UInt64(run)), t = 1_800_000_000
    var phone = ReadingState(), heard: (String, Int)? = nil, watch = WatchMarks()
    var letters: [WatchMarks.Letter] = [], answer: WatchMarks.Answer?
    var truth: [String: Bool] = [:]                       // read, by what you did last
    var wrist: [String: Int] = [:]                        // finished on this Watch and not taken back since
    func at() -> Date { Date(timeIntervalSince1970: TimeInterval(t)) }
    func tell() { answer = .init(read: phone.read.keys.sorted(), name: heard?.0, heard: heard?.1 ?? 0) }
    func deliver(_ l: WatchMarks.Letter) {
        for (id, m) in l.marks { _ = phone.hear(id, read: m.read, at: Date(timeIntervalSince1970: TimeInterval(m.t))) }
        heard = (l.name, max(l.marks.values.map(\.n).max() ?? 0, heard?.0 == l.name ? heard!.1 : 0)); tell()
    }
    for _ in 0..<40 {
        t += Int.random(in: 1...500, using: &d)
        let id = ids.randomElement(using: &d)!
        switch Int.random(in: 0..<12, using: &d) {
        case 0...2: if watch.note(id, read: true, at: at()) { truth[id] = true; wrist[id] = t }; if let l = watch.letter { letters.append(l) }
        case 3: if watch.note(id, read: false, at: at()), let l = watch.letter { letters.append(l) }
        case 4: phone.markRead(id, at: at()); truth[id] = true; tell()
        case 5: if phone.read[id] != nil { phone.markUnread(id, at: at()); truth[id] = false; wrist[id] = nil; tell() }
        case 6: for k in phone.read.keys.sorted() { phone.markUnread(k, at: at()) }; phone.startedFresh = at(); for k in ids { truth[k] = false; wrist[k] = nil }; tell()
        case 7...8: if let l = letters.randomElement(using: &d) { deliver(l); if Bool.random(using: &d) { letters = letters.filter { $0 != l } } }   // late, twice, out of order
        case 9: if let a = answer { watch.hear(a) }
        case 10: letters = []                               // never
        default: watch = try! JSONDecoder().decode(WatchMarks.self, from: JSONEncoder().encode(watch))      // closed and opened
        }
    }
    // A clock that stands still for a second must not matter at the end: both sides speak once more.
    t += 10
    if let l = watch.letter { deliver(l) } else { tell() }
    watch.hear(answer!)
    check(watch.waiting.isEmpty, "the Watch still waits", run)
    for id in ids {
        let onPhone = phone.read[id] != nil
        check(onPhone == watch.isRead(id), "\(id): the two disagree", run)
        check(onPhone == (truth[id] ?? false), "\(id): read \(onPhone), you last said \(truth[id] ?? false)", run)
        if onPhone { check(phone.read[id]!.views >= 1, "views", run) }
    }
    carried += wrist.count
    // The same letter once more changes nothing.
    let before = phone; letters.forEach(deliver); check(phone.read == before.read, "an old letter changed something", run)
    // A Watch set up anew starts its count again, and is heard.
    var new = WatchMarks(); phone.markUnread("MD1", at: at()); t += 10; tell(); new.hear(answer!)
    check(new.note("MD1", read: true, at: at()), "a new Watch", run); deliver(new.letter!); new.hear(answer!)
    check(phone.read["MD1"] != nil && new.waiting.isEmpty, "a new Watch wasn't heard", run); renewed += 1
}
// What comes next: nothing lost, read ones last, your packs' cards about every fifth, and dealing twice changes nothing.
for run in 0..<2000 {
    var d = Dice(s: UInt64(run) &+ 77); let n = Int.random(in: 0...300, using: &d)
    let all = (0..<n).map { "c\($0)" }.shuffled(using: &d), part = [0.0, 0.05, 0.3, 1].randomElement(using: &d)!
    let mine = Set(all.filter { _ in Double.random(in: 0..<1, using: &d) < part }), read = Set(all.filter { _ in Int.random(in: 0..<4, using: &d) == 0 })
    let at = Int.random(in: 0...n, using: &d), passed = Array(all[..<at]), ahead = Array(all[at...])
    let out = WatchOrder.dealt(ahead, after: passed, mine: mine, isRead: read.contains)
    check(out.sorted() == ahead.sorted(), "a story lost or doubled", run)
    let new = out.prefix { !read.contains($0) }; check(new.count == ahead.filter { !read.contains($0) }.count, "a read one in between", run)
    check(WatchOrder.dealt(out, after: passed, mine: mine, isRead: read.contains) == out, "dealing twice", run)
    let own = new.filter(mine.contains).count, rest = new.count - own
    if own > 0, rest >= own * 4 { let k = new.indices.filter { mine.contains(new[$0]) }; check(k[0] <= 4 && zip(k, k.dropFirst()).allSatisfy { $1 - $0 == 5 }, "every fifth", run) }
}
print("ALL RIGHT: \(runs) runs, \(carried) stories finished on the wrist arrived, \(renewed) new Watches heard")
