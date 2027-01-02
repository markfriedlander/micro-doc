//  Combining.swift — one reading history from several devices. The rule only: no iCloud, no
//  files, so that it can be tested on its own (tools/test_combining.swift), and so that the
//  Watch can use the very same one.

import Foundation

// ==== LEGO START: 41 Combining (Dated Notes, One Rule for All Devices) ====

/// When something was done. Later wins. A moment is never earlier than what is already known
/// about the same thing: after a mark from a phone whose clock says 2030, your next tap is
/// "2030, and one more", so a wrong clock can't win for good.
struct Stamp: Codable, Equatable, Comparable {
    var t: Int              // seconds since 1970
    var n = 0
    var by: String          // the device, so that two can never be exactly equal
    static func < (a: Stamp, b: Stamp) -> Bool { (a.t, a.n, a.by) < (b.t, b.n, b.by) }
    static func latest(_ a: Stamp?, _ b: Stamp?) -> Stamp? { a.map { a in b.map { max(a, $0) } ?? a } ?? b }
    /// The stamp for something done at t, after everything already known.
    static func after(_ known: Stamp?, _ t: Int, by: String) -> Stamp {
        guard let known, known.t >= t else { return Stamp(t: t, by: by) }
        return Stamp(t: known.t, n: known.n + 1, by: by)
    }
}

/// The later of two. With one stamp on two different things, which can happen after notes were lost
/// and made again, `tie` decides, the same way on every device: otherwise each would keep its own.
private func laterOf<T>(_ a: T?, _ b: T?, _ at: (T) -> Stamp, tie: (T, T) -> T) -> T? {
    guard let a, let b else { return a ?? b }
    return at(a) == at(b) ? tie(a, b) : at(a) > at(b) ? a : b
}

/// Everything known about one card. Two notes about the same card combine to the same result in
/// any order and however often (each part only ever grows), so no device has to go first.
struct CardNote: Codable, Equatable {
    /// One stretch of having read the card, from the day it was first read until it is marked
    /// unread. Known by that first moment, which two copies of one history share.
    struct Reading: Codable, Equatable { var last: Int; var views: Int; var at: Stamp }
    struct Seen: Codable, Equatable { var first: Int; var at: Stamp }
    struct Return: Codable, Equatable { var step: Int; var last: Int; var at: Stamp }
    struct Flag: Codable, Equatable { var on: Bool; var at: Stamp }

    var readings: [Int: Reading] = [:]
    var unread: Stamp?                     // marked unread: whatever came before is history
    var seen: Seen?
    var returns: [String: Return] = [:]    // "What do you remember?", by device
    var updated: Flag?
    /// The day iCloud received a date that lay in the future, to show instead of it.
    var received: Int?

    static func combined(_ a: CardNote, _ b: CardNote) -> CardNote {
        var c = a
        c.readings.merge(b.readings) { Reading(last: max($0.last, $1.last), views: max($0.views, $1.views), at: max($0.at, $1.at)) }
        c.unread = .latest(a.unread, b.unread)
        c.seen = laterOf(a.seen, b.seen) { $0.at } tie: { Seen(first: min($0.first, $1.first), at: $0.at) }
        c.returns.merge(b.returns) { laterOf($0, $1) { $0.at } tie: { Return(step: max($0.step, $1.step), last: max($0.last, $1.last), at: $0.at) }! }
        c.updated = laterOf(a.updated, b.updated) { $0.at } tie: { Flag(on: $0.on || $1.on, at: $0.at) }
        c.received = [a.received, b.received].compactMap { $0 }.min()
        return c
    }

    var lastStamp: Stamp? {
        (readings.values.map(\.at) + returns.values.map(\.at) + [unread, seen?.at, updated?.at].compactMap { $0 }).max()
    }

    /// What a device shows for this card.
    struct Shown: Equatable {
        var read: ReadingState.Mark?
        var past: [ReadingState.Mark] = []
        var seen: Date?
        var recall: ReadingState.Recall?
        var updated = false
        fileprivate var key: Int?
    }

    /// `fresh`: the last Start fresh on any device, which marks every card unread at once.
    func shown(fresh: Stamp?, now: Int) -> Shown {
        func day(_ t: Int) -> Date {
            Date(timeIntervalSince1970: TimeInterval(t > now ? min(t, received ?? t) : t))
        }
        let edge = Stamp.latest(unread, fresh)
        func live(_ s: Stamp) -> Bool { edge.map { s > $0 } ?? true }
        var out = Shown()
        let inOrder = readings.sorted { $0.key < $1.key }, now = inOrder.filter { live($0.value.at) }
        out.past = inOrder.filter { !live($0.value.at) }.map { .init(firstRead: day($0.key), lastRead: day($0.value.last), views: $0.value.views) }
        if let first = now.first {
            out.key = first.key
            out.read = .init(firstRead: day(first.key), lastRead: day(now.map(\.value.last).max()!), views: now.map(\.value.views).reduce(0, +))
            let back = returns.values.filter { live($0.at) }
            if let step = back.map(\.step).max(), let last = back.map(\.last).max() { out.recall = .init(step: step, last: day(last)) }
        } else if let seen, live(seen.at) { out.seen = day(seen.first) }
        out.updated = updated?.on ?? false
        return out
    }
}

/// What only one device writes: its own reading time, its place, and when Start fresh was chosen on it.
struct DeviceNote: Codable, Equatable {
    struct Place: Codable, Equatable { var card: String; var order: UInt64; var at: Stamp }
    var seconds: [String: Double] = [:]
    var fresh: Stamp?
    var place: Place?

    static func combined(_ a: DeviceNote, _ b: DeviceNote) -> DeviceNote {
        DeviceNote(seconds: a.seconds.merging(b.seconds, uniquingKeysWith: max), fresh: .latest(a.fresh, b.fresh),
                   place: laterOf(a.place, b.place) { $0.at } tie: { ($0.card, $0.order) > ($1.card, $1.order) ? $0 : $1 })
    }
}

/// A pack you added. Its newest version wins; of two with the same number, the later one. Once
/// removed it stays removed everywhere, until it is added again.
struct PackNote: Codable, Equatable {
    struct File: Codable, Equatable {
        var life: Int            // how many times it had been removed when it was added, and one
        var version: Int
        var at: Stamp
        var sha: String          // the .microdoc file itself
        var title: String
        static func < (a: File, b: File) -> Bool { (a.life, a.version, a.at, a.sha) < (b.life, b.version, b.at, b.sha) }
    }
    var file: File
    var removed = 0              // the last life that was ended
    /// When what is known about it (quotations looked up, second opinions) last grew. The records
    /// themselves are joined check by check, so neither device's work is lost.
    var record: Stamp?
    var isHere: Bool { file.life > removed }

    static func combined(_ a: PackNote, _ b: PackNote) -> PackNote {
        PackNote(file: a.file < b.file ? b.file : a.file, removed: max(a.removed, b.removed), record: .latest(a.record, b.record))
    }
}

/// The notes one device keeps, beside its reading marks. Nothing here exists until iCloud is
/// turned on for the first time.
struct Notes: Codable, Equatable {
    var me: String
    var cards: [String: CardNote] = [:]
    var devices: [String: DeviceNote] = [:]
    var packs: [String: PackNote] = [:]
    /// What differs from iCloud's copy, by record name.
    var unsent: Set<String> = []

    /// How notes are written. Raise it with every change an older MicroDoc would lose by writing a
    /// note back (a pack's record, which travels beside its note, included). A note with a higher
    /// number than this is left alone in iCloud and never written over, by this version and later ones.
    static let newestFormat = 1
    var format = Notes.newestFormat
    /// Notes in iCloud that this version can't read: from a newer MicroDoc.
    var newer: Set<String> = []
    struct Envelope<T: Codable>: Codable { var v: Int; var note: T }
    private struct Head: Codable { var v: Int }

    init(me: String) { self.me = me }

    /// MicroDoc was updated since these notes were saved. True if everything in iCloud has to be
    /// looked at again, because something there was left alone as too new.
    mutating func updated() -> Bool {
        guard format < Self.newestFormat else { return false }
        format = Self.newestFormat
        defer { unsent.formUnion(newer.filter { has($0) }); newer = [] }
        return !newer.isEmpty
    }
    private mutating func changed(_ name: String) { if !newer.contains(name) { unsent.insert(name) } }
    private func has(_ name: String) -> Bool {
        switch Self.kind(name) {
        case .card(let id): return cards[id] != nil
        case .device(let id): return devices[id] != nil
        case .pack(let id): return packs[id] != nil
        case nil: return false
        }
    }

    static func cardName(_ id: String) -> String { "card-" + id }
    static func deviceName(_ id: String) -> String { "device-" + id }
    static func packName(_ id: String) -> String { "pack-" + id }

    var fresh: Stamp? { devices.values.compactMap(\.fresh).max() }
    static func second(_ d: Date) -> Int { Int(d.timeIntervalSince1970.rounded(.down)) }

    // MARK: From the reading marks into the notes

    /// The first time, or when one of the two files was lost: everything in the marks joins the
    /// notes. Nothing is taken for cleared only because it is missing.
    mutating func adopt(_ s: inout ReadingState) {
        let ids = Set(s.read.keys).union((s.cleared ?? [:]).keys).union((s.seen ?? [:]).keys).union((s.recall ?? [:]).keys).union(s.updated ?? [])
        for id in ids {
            var c = CardNote()
            func tick(_ d: Date) -> Stamp { .after(c.lastStamp, Self.second(d), by: me) }
            let past = (s.cleared?[id] ?? []).sorted { $0.firstRead < $1.firstRead }
            for m in past { c.readings[Self.second(m.firstRead)] = .init(last: Self.second(m.lastRead), views: m.views, at: tick(m.lastRead)) }
            if let last = past.map(\.lastRead).max() { c.unread = tick(last) }
            if let m = s.read[id] { c.readings[Self.second(m.firstRead)] = .init(last: Self.second(m.lastRead), views: m.views, at: tick(m.lastRead)) }
            if let d = s.seen?[id] { c.seen = .init(first: Self.second(d), at: tick(d)) }
            if let r = s.recall?[id] { c.returns[me] = .init(step: r.step, last: Self.second(r.last), at: tick(r.last)) }
            if s.updated?.contains(id) == true { c.updated = .init(on: true, at: tick(past.last?.lastRead ?? .distantPast)) }
            put(id, CardNote.combined(cards[id] ?? CardNote(), c))
        }
        s.touched = []
        takeTime(s)
    }

    /// What you did since the last time. For the cards you touched, your marks are right.
    mutating func take(_ s: inout ReadingState, now: Int) {
        guard let touched = s.touched else { return adopt(&s) }
        takeTime(s)
        for id in touched { take(id, s, now: now) }
        s.touched = []
    }

    private mutating func takeTime(_ s: ReadingState) {
        var mine = devices[me] ?? DeviceNote()
        for (day, all) in s.readingSeconds ?? [:] {
            let own = all - (s.othersSeconds?[day] ?? 0)
            if own > (mine.seconds[day] ?? 0) + 0.001 { mine.seconds[day] = own }
        }
        if let f = s.startedFresh.map(Self.second), f > (mine.fresh?.t ?? .min) { mine.fresh = Stamp(t: f, by: me) }
        putDevice(mine)
    }

    private mutating func take(_ id: String, _ s: ReadingState, now: Int) {
        var c = cards[id] ?? CardNote()
        let fresh = fresh, before = c.shown(fresh: fresh, now: now)
        func tick(_ t: Int) -> Stamp { .after(.latest(c.lastStamp, fresh), t, by: me) }
        let mark = s.read[id], past = s.cleared?[id] ?? []
        var ended = false
        for m in past where !before.past.contains(where: { $0.firstRead == m.firstRead }) {
            let k = Self.second(m.firstRead)
            if let r = before.read, r.firstRead == m.firstRead, let key = before.key {     // the stretch we knew, and now over
                let at = tick(Self.second(m.lastRead)); grow(&c, key, to: m, from: r, at)
            } else if c.readings[k] == nil { c.readings[k] = .init(last: Self.second(m.lastRead), views: m.views, at: tick(Self.second(m.lastRead))) }
            ended = true
        }
        if before.read != nil || before.seen != nil, mark == nil, s.seen?[id] == nil { ended = true }
        if ended { c.unread = tick(min(now, mark.map { Self.second($0.firstRead) } ?? now)) }
        let known = c.shown(fresh: fresh, now: now)
        if let m = mark {
            if let r = known.read, let key = known.key { let at = tick(Self.second(m.lastRead)); grow(&c, key, to: m, from: r, at) }
            else { c.readings[Self.second(m.firstRead)] = .init(last: Self.second(m.lastRead), views: m.views, at: tick(Self.second(m.lastRead))) }
            if let r = s.recall?[id], r.step > known.recall?.step ?? 0 || r.last > known.recall?.last ?? .distantPast {
                c.returns[me] = .init(step: r.step, last: Self.second(r.last), at: tick(Self.second(r.last)))
            }
        } else if let d = s.seen?[id], known.seen == nil { c.seen = .init(first: Self.second(d), at: tick(Self.second(d))) }
        let updated = s.updated?.contains(id) ?? false
        if updated != known.updated { c.updated = .init(on: updated, at: tick(now)) }
        put(id, c)
    }

    private func grow(_ c: inout CardNote, _ key: Int, to m: ReadingState.Mark, from r: ReadingState.Mark, _ at: Stamp) {
        guard m.lastRead > r.lastRead || m.views > r.views, var x = c.readings[key] else { return }
        x.at = at; x.last = max(x.last, Self.second(m.lastRead)); x.views += max(0, m.views - r.views)
        c.readings[key] = x
    }

    /// Where you are, for a new device to start at.
    mutating func takePlace(_ card: String?, order: UInt64?, now: Int) {
        var mine = devices[me] ?? DeviceNote()
        guard let card, let order, mine.place?.card != card || mine.place?.order != order else { return }
        mine.place = .init(card: card, order: order, at: .after(mine.place?.at, now, by: me))
        putDevice(mine)
    }

    private mutating func put(_ id: String, _ c: CardNote) { if cards[id] != c { cards[id] = c; changed(Self.cardName(id)) } }
    private mutating func putDevice(_ d: DeviceNote) { if devices[me] != d { devices[me] = d; changed(Self.deviceName(me)) } }

    // MARK: Packs

    mutating func packAdded(_ id: String, version: Int, sha: String, title: String, now: Int) {
        let old = packs[id]
        if let old, old.isHere, old.file.sha == sha { return }
        let life = (old?.removed ?? 0) + 1
        packs[id] = PackNote(file: .init(life: life, version: version, at: .after(old?.file.at, now, by: me), sha: sha, title: title),
                             removed: old?.removed ?? 0, record: old?.record)
        changed(Self.packName(id))
    }
    mutating func packRemoved(_ id: String) {
        guard let old = packs[id], old.isHere else { return }
        packs[id]!.removed = old.file.life
        changed(Self.packName(id))
    }
    mutating func packRecordGrew(_ id: String, now: Int) {
        guard let old = packs[id] else { return }
        packs[id]!.record = .after(old.record, now, by: me)
        changed(Self.packName(id))
    }

    // MARK: From iCloud into the notes, and out again

    /// One note, as it travels.
    func payload(_ name: String) -> Data? {
        guard !newer.contains(name) else { return nil }
        let coder = JSONEncoder(); coder.outputFormatting = .sortedKeys
        struct E { let c: JSONEncoder; func encode<T: Codable>(_ t: T) throws -> Data { try c.encode(Envelope(v: Notes.newestFormat, note: t)) } }
        let e = E(c: coder)
        switch Self.kind(name) {
        case .card(let id): return cards[id].flatMap { try? e.encode($0) }
        case .device(let id): return devices[id].flatMap { try? e.encode($0) }
        case .pack(let id): return packs[id].flatMap { try? e.encode($0) }
        case nil: return nil
        }
    }

    enum Kind: Equatable { case card(String), device(String), pack(String) }
    static func kind(_ name: String) -> Kind? {
        for (head, make) in [("card-", Kind.card), ("device-", Kind.device), ("pack-", Kind.pack)] where name.hasPrefix(head) { return make(String(name.dropFirst(head.count))) }
        return nil
    }

    /// A note from iCloud joins ours. `received`: when iCloud got it. What ours has more goes back
    /// out. False if it isn't one this version can read: then it is left alone, now and later.
    @discardableResult
    mutating func receive(_ name: String, _ data: Data, received: Int) -> Bool {
        guard Self.kind(name) != nil else { return false }
        if let head = try? JSONDecoder().decode(Head.self, from: data), head.v <= Self.newestFormat, join(name, data, received) { newer.remove(name); return true }
        newer.insert(name); unsent.remove(name); return false
    }
    private mutating func join(_ name: String, _ data: Data, _ received: Int) -> Bool {
        struct D { func decode<T: Codable>(_ t: T.Type, from d: Data) throws -> T { try JSONDecoder().decode(Envelope<T>.self, from: d).note } }
        let d = D()
        func settle<T: Equatable>(_ mine: T, _ theirs: T) { if mine == theirs { unsent.remove(name) } else { unsent.insert(name) } }
        switch Self.kind(name) {
        case .card(let id):
            guard var theirs = try? d.decode(CardNote.self, from: data) else { return false }
            let sent = theirs, late = theirs.readings.map { max($0.key, $0.value.last) } + theirs.returns.values.map(\.last) + [theirs.seen?.first ?? 0]
            if theirs.received == nil, late.contains(where: { $0 > received + 86_400 }) { theirs.received = received }
            let c = CardNote.combined(cards[id] ?? CardNote(), theirs)
            cards[id] = c; settle(c, sent)
        case .device(let id):
            guard let theirs = try? d.decode(DeviceNote.self, from: data) else { return false }
            let c = DeviceNote.combined(devices[id] ?? DeviceNote(), theirs)
            devices[id] = c; settle(c, theirs)
        case .pack(let id):
            guard let theirs = try? d.decode(PackNote.self, from: data) else { return false }
            let c = packs[id].map { PackNote.combined($0, theirs) } ?? theirs
            packs[id] = c; settle(c, theirs)
        case nil: return false
        }
        return true
    }

    /// iCloud has this now. What changed here in the meantime still has to go.
    mutating func sent(_ name: String, _ data: Data) { if payload(name) == data { unsent.remove(name) } }

    /// Nothing is in iCloud (a new copy): everything has to go.
    mutating func sendEverything() {
        newer = []
        unsent = Set(cards.keys.map(Self.cardName)).union(devices.keys.map(Self.deviceName)).union(packs.keys.map(Self.packName))
    }

    // MARK: From the notes back into the reading marks

    /// What the notes say, into the marks. Call `take` first, so nothing you just did is lost.
    func show(in s: inout ReadingState, now: Int) {
        let fresh = fresh
        var cleared = s.cleared ?? [:], seen = s.seen ?? [:], recall = s.recall ?? [:], updated = s.updated ?? []
        for (id, c) in cards {
            let w = c.shown(fresh: fresh, now: now)
            s.read[id] = w.read; cleared[id] = w.past.isEmpty ? nil : w.past
            seen[id] = w.seen; recall[id] = w.recall
            if w.updated { updated.insert(id) } else { updated.remove(id) }
        }
        s.cleared = cleared; s.seen = seen; s.recall = recall; s.updated = updated
        var others: [String: Double] = [:]
        for (id, d) in devices where id != me { others.merge(d.seconds, uniquingKeysWith: +) }
        // Time only ever grows, so less than was known means notes still to come (after they were lost).
        others.merge(s.othersSeconds ?? [:], uniquingKeysWith: max)
        s.othersSeconds = others
        s.readingSeconds = others.merging(devices[me]?.seconds ?? [:], uniquingKeysWith: +)
    }

    /// The marks now belong to another device (an iPhone set up from this one's backup).
    mutating func moved(to new: String, _ s: inout ReadingState) {
        guard new != me else { return }
        take(&s, now: Self.second(Date()))
        s.othersSeconds = s.readingSeconds
        me = new; s.notesName = new
    }

    /// Where you were last, on any device.
    var latestPlace: DeviceNote.Place? { devices.values.compactMap(\.place).max { $0.at < $1.at } }
}

// ==== LEGO END: 41 Combining (Dated Notes, One Rule for All Devices) ====
