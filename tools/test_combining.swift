// The combining rule on its own, with pretend phones and a pretend iCloud:
//   bash tools/test_combining.sh [runs] [a reading-state.json to carry through unchanged]
// 2000 runs take a few seconds; 6000 for a change to the rule itself.
import Foundation

struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }

/// iCloud: keeps one version of each note, and refuses a save from someone who hasn't seen the newest.
final class Cloud { var notes: [String: (data: Data, no: Int, at: Int)] = [:] }

final class Phone {
    var state = ReadingState(), notes: Notes?, known: [String: Int] = [:]
    let name: String, skew: Int
    var savedState = ReadingState(), savedNotes: Notes?      // what is on "disk"
    init(_ n: String, skew: Int = 0) { name = n; self.skew = skew }
    func clock(_ t: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(t + skew)) }
    func save() { savedState = state }
    func settle(_ t: Int, crash: Bool = false) {
        guard notes != nil else { return }
        notes!.take(&state, now: t + skew); savedNotes = notes
        if crash { state = savedState; return }             // closed between the two saves
        save()
    }
    /// The notes were lost or damaged (CloudCopy.newNotes does the same).
    func loseNotes(_ t: Int) {
        guard notes != nil else { return }
        notes = Notes(me: name); known = [:]; state.touched = nil; settle(t)
    }
    /// The reading marks were lost, and come back out of the notes (CloudCopy.start).
    func loseMarks(_ t: Int) {
        guard notes != nil else { return }
        settle(t); state = ReadingState(); settle(t); notes!.show(in: &state, now: t + skew); save()
    }
    func turnOn(_ t: Int) { if notes == nil { notes = Notes(me: name) }; settle(t) }
    func fetch(_ c: Cloud, _ t: Int, _ d: inout Dice, all: Bool, crash: Bool = false) {
        guard notes != nil else { return }
        settle(t)
        for (k, v) in c.notes.shuffled(using: &d) where (known[k] ?? 0) < v.no && (all || Bool.random(using: &d)) {
            precondition(notes!.receive(k, v.data, received: v.at)); known[k] = v.no
        }
        savedNotes = notes
        notes!.show(in: &state, now: t + skew)
        if crash { state = savedState; notes!.show(in: &state, now: t + skew) }    // the next launch shows the notes again
        save()
    }
    func send(_ c: Cloud, _ t: Int, _ d: inout Dice, all: Bool) {
        guard notes != nil else { return }
        settle(t)
        for k in notes!.unsent.shuffled(using: &d) where all || Bool.random(using: &d) {
            if let v = c.notes[k], v.no != known[k] ?? 0 { _ = notes!.receive(k, v.data, received: v.at); known[k] = v.no }
            guard notes!.unsent.contains(k), let p = notes!.payload(k) else { continue }
            let no = (c.notes[k]?.no ?? 0) + 1
            c.notes[k] = (p, no, t); known[k] = no; notes!.sent(k, p)
        }
        savedNotes = notes
        notes!.show(in: &state, now: t + skew); save()
    }
}

func same(_ a: ReadingState, _ b: ReadingState) -> String? {
    if a.read != b.read { return "read" }
    if (a.cleared ?? [:]).filter({ !$0.value.isEmpty }) != (b.cleared ?? [:]).filter({ !$0.value.isEmpty }) { return "history" }
    if (a.seen ?? [:]) != (b.seen ?? [:]) { return "seen" }
    if (a.recall ?? [:]) != (b.recall ?? [:]) { return "recall" }
    if (a.updated ?? []) != (b.updated ?? []) { return "updated" }
    let x = a.readingSeconds ?? [:], y = b.readingSeconds ?? [:]
    if Set(x.keys) != Set(y.keys) || x.contains(where: { abs($0.value - y[$0.key]!) > 0.01 }) { return "time" }
    return nil
}

var bad = 0
func expect(_ ok: Bool, _ what: @autoclosure () -> String) { if !ok { bad += 1; if bad <= 12 { print("WRONG:", what()) } } }

/// One life of some phones. `skews`: how wrong each clock is.
func life(_ seed: Int, skews: [Int], steps: Int, losses: Bool = false) {
    var d = Dice(s: UInt64(seed)), t = 1_800_000_000
    let c = Cloud(), phones = skews.enumerated().map { Phone("p\($0.offset)", skew: $0.element) }
    let right = skews.allSatisfy { $0 == 0 }, cards = (0..<6).map { "MD00000\($0)" }
    var last: [String: Bool] = [:], firsts: [String: Set<Int>] = [:], seconds = 0.0
    for p in phones where Int.random(in: 0..<3, using: &d) == 0 { p.turnOn(t) }
    for _ in 0..<steps {
        t += Int.random(in: 1...4000, using: &d)
        let p = phones.randomElement(using: &d)!, id = cards.randomElement(using: &d)!, was = p.state.read[id]
        switch Int.random(in: 0..<20, using: &d) {
        case 0..<6: p.state.markRead(id, at: p.clock(t)); last[id] = true
            if was == nil { firsts[id, default: []].insert(t + p.skew) }
        case 6..<8: if was != nil || p.state.seen?[id] != nil { p.state.markUnread(id); p.settle(t); last[id] = false }
        case 8: p.state.markSeen(id, at: p.clock(t))
        case 9: if was != nil { p.state.markReturned(id, at: p.clock(t)) }
        case 10: if was != nil { p.state.markUnread(id); p.state.setUpdated(id, true); p.settle(t); last[id] = false }
        case 11: p.state.setUpdated(id, false)
        case 12: let s = Double(Int.random(in: 1...90, using: &d)); seconds += s; p.state.readingSeconds = (p.state.readingSeconds ?? [:]).merging(["day\(t / 86_400)": s], uniquingKeysWith: +)
        case 13: p.settle(t, crash: p.notes != nil && Bool.random(using: &d))
        case 14: if p.notes == nil { p.turnOn(t) } else if losses { if Bool.random(using: &d) { p.loseNotes(t) } else { p.loseMarks(t) } }
        case 15, 16: p.fetch(c, t, &d, all: Bool.random(using: &d), crash: Bool.random(using: &d))
        case 17, 18: p.send(c, t, &d, all: Bool.random(using: &d))
        default:
            if Int.random(in: 0..<4, using: &d) == 0 {
                for x in Array(p.state.read.keys) { p.state.markUnread(x) }
                p.state.startedFresh = p.clock(t).wholeSecond; p.settle(t)
                if p.notes != nil { for x in cards { last[x] = false } } else { for x in p.state.cleared?.keys.map({ $0 }) ?? [] { last[x] = last[x] } }
            }
        }
        p.save()
    }
    // Turned on everywhere, and everyone hears everything.
    for p in phones { p.turnOn(t) }
    for _ in 0..<3 { for p in phones { t += 10; p.fetch(c, t, &d, all: true); p.send(c, t, &d, all: true) } }
    for p in phones { t += 1; p.fetch(c, t, &d, all: true) }
    for p in phones.dropFirst() {
        if right { let w = same(phones[0].state, p.state); expect(w == nil, "life \(seed): \(p.name) shows another \(w!) than p0"); continue }
        // A phone that believes it is another year shows other dates, but never other cards.
        let a = phones[0].state, b = p.state
        expect(phones[0].notes!.cards == p.notes!.cards, "life \(seed): \(p.name) knows something else than p0")
        expect(Set(a.read.keys) == Set(b.read.keys) && Set((a.seen ?? [:]).keys) == Set((b.seen ?? [:]).keys) && a.updated == b.updated
               && (a.cleared ?? [:]).mapValues(\.count) == (b.cleared ?? [:]).mapValues(\.count), "life \(seed): \(p.name) shows other cards than p0")
    }
    for p in phones {
        expect(p.notes!.unsent.isEmpty, "life \(seed): \(p.name) never comes to rest")
        expect(abs((p.state.readingSeconds ?? [:]).values.reduce(0, +) - seconds) < 0.01, "life \(seed): time \((p.state.readingSeconds ?? [:]).values.reduce(0, +)) not \(seconds)")
        if right { for (id, f) in firsts {
            let have = Set((p.notes!.cards[id]?.readings.keys).map(Array.init) ?? [])
            // Two phones' readings that overlap show as one stretch. If the notes were lost, that stretch is what remains.
            let all = p.notes!.cards[id]?.readings ?? [:]
            expect(losses ? f.allSatisfy { x in all.contains { $0.key <= x && $0.value.last >= x } } : f.isSubset(of: have), "life \(seed): a reading of \(id) is gone")
        } }
    }
    // Whatever you do next, on any phone, holds on all of them, even after a wrong clock.
    for id in cards {
        t += 5; let p = phones.randomElement(using: &d)!, read = Bool.random(using: &d)
        if read { p.state.markRead(id, at: p.clock(t)) } else { p.state.markSeen(id, at: p.clock(t)); p.state.markUnread(id) }
        p.send(c, t, &d, all: true)
        for q in phones { q.fetch(c, t, &d, all: true); expect((q.state.read[id] != nil) == read, "life \(seed): the last tap on \(id) (\(read)) doesn't hold on \(q.name), skews \(skews)") }
    }
}

/// Right clocks, everyone on from the start: the last thing done in real time is what counts.
func lastWins(_ seed: Int) {
    var d = Dice(s: UInt64(seed)), t = 1_800_000_000
    let c = Cloud(), phones = (0..<3).map { Phone("p\($0)") }; phones.forEach { $0.turnOn(t) }
    var last: [String: Bool] = [:]
    for _ in 0..<120 {
        t += Int.random(in: 1...500, using: &d)
        let p = phones.randomElement(using: &d)!, id = "MD00000\(Int.random(in: 0..<5, using: &d))"
        switch Int.random(in: 0..<8, using: &d) {
        case 0..<3: p.state.markRead(id, at: p.clock(t)); last[id] = true; if Bool.random(using: &d) { p.settle(t) }
        case 3: if p.state.read[id] != nil { p.state.markUnread(id); p.settle(t); last[id] = false }
        case 4: if Int.random(in: 0..<5, using: &d) == 0 { p.state.read.keys.map { $0 }.forEach { p.state.markUnread($0) }; p.state.startedFresh = p.clock(t); p.settle(t); last = last.mapValues { _ in false } }
        case 5: p.fetch(c, t, &d, all: false)
        default: p.send(c, t, &d, all: false)
        }
        p.save()
    }
    for _ in 0..<2 { for p in phones { t += 1; p.send(c, t, &d, all: true); p.fetch(c, t, &d, all: true) } }
    for p in phones { p.fetch(c, t, &d, all: true); for (id, r) in last { expect((p.state.read[id] != nil) == r, "last wins \(seed): \(id) on \(p.name) should be \(r ? "read" : "unread")") } }
}

/// Combining gives the same in any order, and however often.
func algebra(_ seed: Int) {
    var d = Dice(s: UInt64(seed))
    func stamp() -> Stamp { Stamp(t: Int.random(in: 0..<4, using: &d), n: Int.random(in: 0..<2, using: &d), by: ["a", "b", "c"].randomElement(using: &d)!) }
    // Two different things may carry one stamp (after notes were lost and made again): still one result.
    func note() -> CardNote {
        var c = CardNote()
        for _ in 0..<Int.random(in: 0..<3, using: &d) { c.readings[Int.random(in: 0..<3, using: &d)] = .init(last: Int.random(in: 0..<9, using: &d), views: Int.random(in: 1..<5, using: &d), at: stamp()) }
        if Bool.random(using: &d) { c.unread = stamp() }
        if Bool.random(using: &d) { c.seen = .init(first: Int.random(in: 0..<9, using: &d), at: stamp()) }
        if Bool.random(using: &d) { let s = stamp(); c.returns[s.by] = .init(step: Int.random(in: 0..<4, using: &d), last: Int.random(in: 0..<9, using: &d), at: s) }
        if Bool.random(using: &d) { c.updated = .init(on: Bool.random(using: &d), at: stamp()) }
        return c
    }
    func pack() -> PackNote { let s = stamp(); return PackNote(file: .init(life: Int.random(in: 1..<3, using: &d), version: Int.random(in: 1..<3, using: &d), at: s, sha: "\(Int.random(in: 0..<3, using: &d))", title: ""), removed: Int.random(in: 0..<3, using: &d), record: stamp()) }
    func place() -> DeviceNote { DeviceNote(place: .init(card: ["x", "y"].randomElement(using: &d)!, order: UInt64.random(in: 0..<3, using: &d), at: stamp())) }
    let u = place(), v = place(), w = place()
    expect(DeviceNote.combined(u, v) == DeviceNote.combined(v, u) && DeviceNote.combined(u, .combined(v, w)) == DeviceNote.combined(.combined(u, v), w), "algebra \(seed), device")
    let a = note(), b = note(), c = note(), x = pack(), y = pack(), z = pack()
    expect(CardNote.combined(a, b) == CardNote.combined(b, a) && CardNote.combined(a, .combined(b, c)) == CardNote.combined(.combined(a, b), c) && CardNote.combined(a, a) == a, "algebra \(seed), card")
    expect(PackNote.combined(x, y) == PackNote.combined(y, x) && PackNote.combined(x, .combined(y, z)) == PackNote.combined(.combined(x, y), z) && PackNote.combined(x, x) == x, "algebra \(seed), pack")
}

/// A note from a newer MicroDoc: left alone by this one, whatever you do here; read once this one is updated.
func newerNotes() {
    let t = 1_800_000_000, day = Date(timeIntervalSince1970: TimeInterval(t))
    var s = ReadingState(), n = Notes(me: "old"); n.take(&s, now: t)
    s.markRead("MD000001", at: day); s.markRead("MD000002", at: day); n.take(&s, now: t)
    let name = Notes.cardName("MD000001"), mine = n.payload(name)!
    let future = Data("{\"v\":\(Notes.newestFormat + 1),\"note\":{\"something\":\"new\"}}".utf8)
    for strange in [future, Data("{\"v\":1,\"note\":{}}".utf8), Data("not a note".utf8), Data()] {
        var m = n
        expect(!m.receive(name, strange, received: t), "a note it can't read was taken in")
        expect(m.payload(name) == nil && !m.unsent.contains(name), "it would be written over")
        var r = s; r.markUnread("MD000001"); m.take(&r, now: t + 5)
        expect(m.payload(name) == nil && !m.unsent.contains(name), "it would be written over after a tap")
        expect(m.unsent.contains(Notes.cardName("MD000002")), "other notes don't go out any more")
        var shown = r; m.show(in: &shown, now: t + 6); expect(shown.read["MD000001"] == nil, "the tap doesn't hold here")
        m = try! JSONDecoder().decode(Notes.self, from: JSONEncoder().encode(m))
        expect(!m.updated(), "nothing was updated"); m.format = 0
        expect(m.updated() && m.newer.isEmpty && m.unsent.contains(name) && m.payload(name) != nil, "after an update it is still left alone")
        expect(m.receive(name, mine, received: t) && !m.updated(), "a readable one isn't taken in")
    }
}

/// Two phones' real records, before iCloud is turned on: what would each show afterwards?
func compare(_ a: String, _ b: String) throws {
    let before = try [a, b].map { try JSONDecoder.iso.decode(ReadingState.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) }
    var after = before, notes = [Notes(me: "a"), Notes(me: "b")]; let now = Notes.second(Date())
    for i in 0..<2 { after[i].touched = nil; notes[i].take(&after[i], now: now) }
    for _ in 0..<2 { for i in 0..<2 { for k in notes[1 - i].unsent { if let d = notes[1 - i].payload(k) { _ = notes[i].receive(k, d, received: now) } } } }
    for i in 0..<2 { notes[i].show(in: &after[i], now: now) }
    expect(same(after[0], after[1]) == nil, "the two phones don't agree: \(same(after[0], after[1]) ?? "")")
    for i in 0..<2 {
        let x = before[i], y = after[i], was = Set(x.read.keys), now = Set(y.read.keys)
        func h(_ s: ReadingState) -> String { String(format: "%.1f h", (s.readingSeconds ?? [:]).values.reduce(0, +) / 3600) }
        print("phone \(i + 1): read \(was.count) -> \(now.count); seen \(x.seen?.count ?? 0) -> \(y.seen?.count ?? 0); with history \(x.cleared?.count ?? 0) -> \(y.cleared?.count ?? 0); time \(h(x)) -> \(h(y)); started fresh \(x.startedFresh.map { "\($0)" } ?? "never noted")")
        print("   would turn unread:", was.subtracting(now).sorted(), " would become read:", now.subtracting(was).sorted())
    }
}

// One part per process, so that they run side by side (tools/test_combining.sh).
let runs = Int(CommandLine.arguments[1])!, part = CommandLine.arguments[2], year = 31_536_000
switch part {
case "order":
    for i in 0..<runs * 5 { algebra(i) }
    print("any order, any number of times:", runs * 5, "tries")
    for i in 0..<runs { lastWins(i) }
    print("right clocks, the last thing done wins:", runs, "lives of three phones")
case "two":
    for i in 0..<runs { life(i, skews: [0, 0], steps: 80) }
    print("two phones, the same on both, nothing lost:", runs, "lives")
case "three":
    for i in 0..<runs { life(i + 1_000_000, skews: [0, 0, 0], steps: 120) }
    print("three phones, the same on all, nothing lost:", runs, "lives")
case "clocks":
    for i in 0..<runs { life(i + 2_000_000, skews: [[0, 3 * year], [0, -20 * year], [0, 7200, -400], [5 * year, -5 * year]][i % 4], steps: 80) }
    print("the same with wrong clocks:", runs, "lives")
case "lost":
    for i in 0..<runs { life(i + 3_000_000, skews: [[0, 0], [0, 0, 0]][i % 2], steps: 100, losses: true) }
    print("notes or marks lost now and then, and nothing missing:", runs, "lives")
    newerNotes()
    print("a newer MicroDoc's notes are left alone, and read after an update")
case "compare":
    try compare(CommandLine.arguments[3], CommandLine.arguments[4])
default: break
}
if part == "file" {
    var s = try JSONDecoder.iso.decode(ReadingState.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
    s.recall = s.recall?.filter { s.read[$0.key] != nil }      // a return belongs to a reading
    var mine = s, n = Notes(me: "x"); let now = Notes.second(Date())
    n.adopt(&mine); n.show(in: &mine, now: now)
    expect(same(s, mine) == nil, "the real file comes back with another \(same(s, mine) ?? "")")
    var other = ReadingState(); var m = Notes(me: "y"); m.adopt(&other)
    for k in n.unsent { _ = m.receive(k, n.payload(k)!, received: now) }
    m.show(in: &other, now: now)
    expect(same(s, other) == nil, "an empty phone shows another \(same(s, other) ?? "")")
    let t0 = Date(); _ = try JSONEncoder().encode(n); let size = n.unsent.reduce(0) { $0 + n.payload($1)!.count }
    print("the real file, through the notes and onto an empty phone: \(s.read.count) read, \(s.cleared?.count ?? 0) with history, \(n.unsent.count) notes, \(size) bytes; encoding them \(Int(Date().timeIntervalSince(t0) * 1e6)) µs")
}
if bad > 0 { print("\(bad) WRONG in \(part)") }; exit(bad == 0 ? 0 : 1)
