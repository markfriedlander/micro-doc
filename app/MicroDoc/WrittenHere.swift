import SwiftUI

// ==== LEGO START: 36 A Pack Written Directly (Last Choices, Reading the Cards, Building the Pack) ====

/// What the person chose last time, so it can be offered first. Nothing is sent without a tap.
enum LastChoice: String {
    case writer = "lastWriter", checker = "lastChecker", count = "lastCount"
    static let other = "other"
    var value: String? {
        get { UserDefaults.standard.string(forKey: rawValue) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }
    /// The AIs MicroDoc can ask, then any other: the last one used comes first.
    var order: [String] {
        let all = AI.allCases.map(\.rawValue) + [Self.other]
        return all.filter { $0 == value } + all.filter { $0 != value }
    }
}

/// The cards an AI has written so far, as it wrote them, kept on the phone until all are here.
/// Ten are asked for at a time; if a round fails, the ones already written stay.
struct Draft {
    static let round = 10
    let packID: String
    var cards: [[String: Any]] = []
    private var file: URL { PackStore.root.appendingPathComponent("direct/\(packID)-draft.json") }

    init(_ packID: String) {
        self.packID = packID
        cards = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
    }
    func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: cards).write(to: file, options: .atomic)
    }
    func remove() { for f in [file, pagesFile] { try? FileManager.default.removeItem(at: f) } }

    /// Pages opened by an attempt that was broken off, so the next one needn't look for them again.
    private var pagesFile: URL { file.deletingLastPathComponent().appendingPathComponent("\(packID)-pages.json") }
    var pages: [String] { (try? Data(contentsOf: pagesFile)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
    func keep(pages new: [String]) {
        let had = pages, all = had + new.filter { !had.contains($0) }
        if !all.isEmpty { try? JSONEncoder().encode(Array(all.suffix(150))).write(to: pagesFile, options: .atomic) }
    }

    /// The ids still to be written, in order.
    func missing(from first: Int, count: Int) -> [String] {
        let have = Set(cards.compactMap { $0["id"] as? String })
        return (first..<(first + count)).map { String(format: "MD%06d", $0) }.filter { !have.contains($0) }
    }
    var titles: [String] { cards.compactMap { ($0["subject"] as? [String: Any])?["title"] as? String } }

    /// Keep every card that can be read and isn't here yet; how many that was.
    mutating func add(_ reply: String, first: Int, count: Int) throws -> Int {
        var open = missing(from: first, count: count), n = 0
        for var c in Self.read(reply) where !open.isEmpty {
            let id = (c["id"] as? String).flatMap { open.contains($0) ? $0 : nil } ?? open[0]
            c["id"] = id; open.removeAll { $0 == id }
            cards.append(c); n += 1
        }
        if n > 0 { try save() }
        return n
    }

    /// Each card stands alone between <card> and </card>, so one that can't be read costs only itself.
    static func read(_ reply: String) -> [[String: Any]] {
        reply.components(separatedBy: "<card>").dropFirst().compactMap { part in
            guard let end = part.range(of: "</card>") else { return nil }
            var s = String(part[..<end.lowerBound])
            guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else { return nil }
            s = String(s[a...b])
            return (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
        }
    }

    /// One card made safe to keep, with its drawings as files of their own; nil if it can't stand as a card.
    /// The AI's words are never changed here, only dropped where they can't be used.
    static func finish(_ given: [String: Any], id: String, known: Set<String>, categories: Set<String>) -> (card: [String: Any], files: [(name: String, data: Data)])? {
        var c = given, files: [(name: String, data: Data)] = []
        c["id"] = id; c["format"] = 2; c["revision"] = 1
        func https(_ v: Any?) -> Bool { (v as? String)?.hasPrefix("https://") == true && (v as? String).flatMap(URL.init(string:)) != nil }
        func only(_ key: String, _ ok: ([String: Any]) -> Bool) { c[key] = (c[key] as? [[String: Any]] ?? []).filter(ok) }
        func draw(_ d: [String: Any]?, _ name: String) -> [String: Any]? {
            guard let d, let svg = (d["svg"] as? String).flatMap(LineDrawing.text), LineDrawing(svg) != nil else { return nil }
            files.append(("assets/\(name)", Data(svg.utf8)))
            return ["file": name, "description": d["description"] as? String ?? ""]
        }
        only("sources") { https($0["url"]) }
        only("links") { https($0["url"]) }
        only("experience") { https($0["url"]) && ["apple_music", "youtube", "web"].contains($0["type"] as? String ?? "") }
        only("related") { known.contains($0["id"] as? String ?? "") && $0["id"] as? String != id }
        only("constellations") { $0["id"] is String && $0["name"] is String }
        guard let from = c["sources"] as? [[String: Any]], !from.isEmpty else { return nil }
        if !categories.contains(c["category"] as? String ?? "") { c["category"] = "Society" }

        c["drawing"] = draw(c["drawing"] as? [String: Any], "\(id)-drawing.svg")
        let beats = c["story"] as? [[String: Any]] ?? []
        c["story"] = beats.enumerated().map { i, b -> [String: Any] in
            var b = b
            if var p = draw(b["picture"] as? [String: Any], "\(id)-b\(i + 1).svg") { p["kind"] = "drawing"; b["picture"] = p } else { b["picture"] = nil }
            return b
        }
        // No photographs come this way: an image is linked, or there is only the drawing.
        let i = c["image"] as? [String: Any] ?? [:]
        c["image"] = https(i["link"]) ? ["status": "linked", "link": i["link"]!, "description": i["description"] as? String ?? "", "credit": i["credit"] as? String ?? ""]
                                      : ["status": "missing"]
        for k in c.keys where c[k] is NSNull { c[k] = nil }
        guard (try? Corrections.decode(c)) != nil else { return nil }
        return (c, files)
    }

    /// The whole draft as a pack, put into the library through the same checks as any other.
    /// Returns how many cards went in.
    func build(title: String, producer: String, first: Int, count: Int, library: [Card]) throws -> Int {
        let ids = (first..<(first + count)).map { String(format: "MD%06d", $0) }
        let known = Set(library.map(\.id)).union(ids), kinds = Set(library.map(\.category))
        let ready = cards.compactMap { c in (c["id"] as? String).flatMap { ids.contains($0) ? Self.finish(c, id: $0, known: known, categories: kinds) : nil } }
        guard !ready.isEmpty else { throw PackError.missing("cards.json") }
        let here = Set(library.map(\.id)).union(ready.compactMap { $0.card["id"] as? String })
        let whole = ready.map { r -> [String: Any] in
            var c = r.card
            c["related"] = (c["related"] as? [[String: Any]] ?? []).filter { here.contains($0["id"] as? String ?? "") }
            return c
        }
        let staged = try Making.write(cards: whole, assets: ready.flatMap(\.files), packID: packID, version: 1, title: title, producer: producer)
        defer { try? FileManager.default.removeItem(at: staged) }
        try PackStore.commit(try PackStore.stage(staged, against: library), applyRevisions: false)
        return whole.count
    }
}

extension AppModel {
    /// One question at a time (owner, 2026-12-28): what is going on elsewhere, in words, or nil.
    func busy(besides packID: String? = nil) -> String? {
        guard let m = making.first(where: { ($0.stage == .asking || $0.stage == .writing) && $0.packID != packID }), let ai = m.asked else { return nil }
        return "\(ai.rawValue) is \(m.stage == .writing ? "writing" : "checking") \u{201C}\(m.topic)\u{201D}. MicroDoc asks one thing at a time, so you can ask here when that\u{2019}s done."
    }

    /// Have an AI write the pack, or go on with one it hasn't finished.
    func write(_ ai: AI, _ packID: String) async {
        guard var m = making.first(where: { $0.packID == packID }), m.stage == .beingWritten, busy(besides: packID) == nil else { return }
        if m.firstID == nil { m.firstID = CommissionPrompt.reserveBlock(avoiding: Set(cards.map(\.id))) }
        m.stage = .writing; m.trouble = nil; m.asked = ai; m.askedAt = .now; m.rounds = 0
        updateMaking(m)
        LastChoice.writer.value = ai.rawValue
        asking[packID] = Asking()
        let usual = AskTimes.perCard(.seconds, ai, writing: true)
        asking[packID]?.carried = Carrier.shared.start(packID, title: "\(ai.rawValue) is writing \(m.topic)", usual: (usual > 0 ? usual : 90) * Double(m.count)) { [weak self] in
            Task { await DirectAsk.shared.stop(packID) }
            self?.stopWaiting(packID, .cutOff)
        }
        await askForCards(packID)
    }

    private func askForCards(_ packID: String) async {
        do {
            guard var m = making.first(where: { $0.packID == packID }), let ai = m.asked, let first = m.firstID, let id = UUID(uuidString: packID) else { return }
            let secret = try await ai.secret()
            try await ModelChoice.shared.refresh(ai)
            let model = ModelChoice.shared.model(ai), draft = Draft(packID)
            guard making.first(where: { $0.packID == packID })?.stage == .writing else { return }        // stopped meanwhile
            m.askedModel = model; m.rounds = (m.rounds ?? 0) + 1
            updateMaking(m)
            let ids = Array(draft.missing(from: first, count: m.count).prefix(Draft.round))
            if ids.isEmpty { return await makePack(packID) }            // all written; only the pack was still to be made
            let written = draft.cards.compactMap { c in (c["id"] as? String).map { "\((c["subject"] as? [String: Any])?["title"] as? String ?? "") [\($0)]" } }
            let question = CommissionPrompt.build(topic: m.topic, count: m.count, cards: cards, idStart: first, packID: id,
                                                  today: String(ISO8601DateFormatter().string(from: .now).prefix(10)), direct: .init(ids: ids, written: written, opened: draft.pages))
            try DirectAsk.shared.ask(ai, DirectAsk.body(ai, model: model.id, question: question, cards: ids.count, writing: true), about: packID, secret: secret)
        } catch { stopWaiting(packID, Self.plain(error)) }
    }

    /// Cards have come back. Keep them, ask for the rest if there is one, and otherwise make the pack.
    func takeCards(_ packID: String) async {
        guard UIApplication.shared.applicationState != .background || Carrier.shared.carries(packID), asking[packID]?.landing != true,
              let m = making.first(where: { $0.packID == packID }), let first = m.firstID, let ai = m.asked, let reply = DirectAsk.savedAnswer(packID) else { return }
        do {
            var draft = Draft(packID)
            let new = try draft.add(reply, first: first, count: m.count), open = draft.missing(from: first, count: m.count)
            DirectAsk.fileAway(packID, record: packID)
            DirectAsk.shared.note("\(new) cards read, \(open.count) to come")
            if new > 0, !open.isEmpty, (m.rounds ?? 1) <= (m.count + Draft.round - 1) / Draft.round, asking[packID] != nil {
                asking[packID]?.now = AskWatch(); asking[packID]?.heard = .now
                return await askForCards(packID)
            }
            guard !draft.cards.isEmpty else { throw DirectError.other("\(ai.rawValue)\u{2019}s answer held no cards MicroDoc could read. Nothing was changed.") }
            await makePack(packID)
        } catch { stopWaiting(packID, Self.plain(error)) }
    }

    /// Turn the kept cards into a pack, add it to the library and look up its quotations.
    private func makePack(_ packID: String) async {
        guard var m = making.first(where: { $0.packID == packID }), let first = m.firstID, let ai = m.asked else { return }
        do {
            let draft = Draft(packID)
            asking[packID, default: Asking()].landing = true
            Carrier.shared.tell(packID, "Making the drawings")
            let time = UIApplication.shared.beginBackgroundTask()
            defer { UIApplication.shared.endBackgroundTask(time) }
            let writer = m.askedModel?.name ?? ai.rawValue, topic = m.topic, count = m.count, library = cards
            let made = try await Task.detached { try draft.build(title: topic, producer: writer, first: first, count: count, library: library) }.value
            reloadLibrary()
            m = PackInTheMaking(packID: packID, topic: topic, count: made, prompt: nil, started: m.started, stage: .writing, quotes: nil, writtenBy: writer, asked: ai)
            updateMaking(m)
            draft.remove()
            DirectAsk.shared.note("pack made, \(made) cards")
            Carrier.shared.tell(packID, "Looking up its quotations")
            await lookUpQuotes(packID) { done, of in Task { @MainActor in self.asking[packID]?.done = done; self.asking[packID]?.of = of; Carrier.shared.tell(packID, nil) } }
            asking[packID] = nil
            Carrier.shared.finish(packID, well: true)
            Announce.say("Your cards are here")
        } catch { stopWaiting(packID, Self.plain(error)) }
    }

    /// Writing was broken off (Stop, a limit, a lost connection, MicroDoc closed): keep what was finished.
    func keepCards(_ partial: String, pages: [String] = [], _ packID: String) {
        guard let m = making.first(where: { $0.packID == packID }), m.stage == .writing || m.stage == .beingWritten, let first = m.firstID else { return }
        var draft = Draft(packID)
        let n = (try? draft.add(partial, first: first, count: m.count)) ?? 0
        draft.keep(pages: pages)
        DirectAsk.shared.note("broken off, \(n) cards and \(draft.pages.count) pages kept")
    }

    func forgetWriting(_ packID: String) { Draft(packID).remove(); try? FileManager.default.removeItem(at: DirectAsk.file(packID, "events")); forgetMaking(packID) }
}

/// A tappable line with a second line under it: who to ask, and what that means.
struct ChoiceRow: View {
    @Environment(\.palette) private var p
    let name: String, what: String, act: () -> Void
    var body: some View {
        Button(action: act) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(Typeface.body).foregroundStyle(p.headline)
                    Text(what).smallNote(p)
                }
                Spacer(minLength: 12)
                Text("›").foregroundStyle(p.secondary).accessibilityHidden(true)
            }
            .padding(.vertical, 12).underline(p).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Can't be tapped just now, and looks it.
    func resting(_ yes: Bool) -> some View { disabled(yes).opacity(yes ? 0.45 : 1) }
}

/// Who should write it: an AI MicroDoc can ask, or any other, the last one used first.
struct WriterChoice: View {
    @State private var addingKey = false
    @State private var sending: Sending?
    @Environment(\.palette) private var p
    let cards: Int
    let busy: String?
    let write: (AI) -> Void
    let copy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let busy { Text(busy).font(Typeface.body).foregroundStyle(p.body).padding(.vertical, 10) }
            ForEach(LastChoice.writer.order, id: \.self) { who in
                Group { switch who {
                case AI.claude.rawValue:
                    ChoiceRow(name: "Claude", what: ClaudeAccount.shared.hasKey ? "\(ModelChoice.shared.model(.claude).name), with your key.\(cost)\(time(.claude))" : "Add your own key first.") {
                        if ClaudeAccount.shared.hasKey { $sending.ask(.claude, .writing) { write(.claude) } } else { addingKey = true }
                    }
                default: ChoiceRow(name: AI.another, what: "Copy the prompt, bring back the file.", act: copy)
                } }
                .resting(busy != nil && who != LastChoice.other)
            }
        }
        .popUp(isPresented: $addingKey) { ClaudeKeyView().environment(\.palette, p) }
        .asksBeforeSending($sending)
    }
    private func time(_ ai: AI) -> String {
        guard AskTimes.perCard(.seconds, ai, writing: true) > 0 else { return "" }
        let s = AskTimes.time(cards: cards, ai, writing: true)
        return " \(s.prefix(1).uppercased() + s.dropFirst())."
    }
    private var cost: String {
        guard AskTimes.perCard(.dollars, .claude, writing: true) > 0 else { return " Costs more than a check does." }
        let s = AskTimes.cost(cards: cards, .claude, writing: true)
        return " \(s.prefix(1).uppercased() + s.dropFirst())."
    }
}

// ==== LEGO END: 36 A Pack Written Directly (Last Choices, Reading the Cards, Building the Pack) ====
