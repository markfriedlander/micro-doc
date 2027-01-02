//  WatchLink.swift — the phone's half of the line to the Watch. It works without iCloud.

import WatchConnectivity

// ==== LEGO START: 52 Watch Link (Hears What You Read on the Watch, Tells It What You've Read, Sends Your Packs) ====

@MainActor
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    private weak var model: AppModel?
    private var telling: Task<Void, Never>?
    /// How far which Watch has been heard: with this it can let go of what it still keeps.
    private var heard: (name: String, n: Int)? {
        get { UserDefaults.standard.string(forKey: "watchName").map { ($0, UserDefaults.standard.integer(forKey: "watchHeard")) } }
        set { UserDefaults.standard.set(newValue?.name, forKey: "watchName"); UserDefaults.standard.set(newValue?.n ?? 0, forKey: "watchHeard") }
    }

    func start(_ m: AppModel) {
        model = m
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self; WCSession.default.activate()
    }

    /// Your marks changed: the Watch hears it a moment later, once for many.
    func soon() {
        guard WCSession.isSupported(), telling == nil else { return }
        telling = Task { try? await Task.sleep(for: .seconds(1)); telling = nil; tell(); await sendPacks() }
    }

    // MARK: Your packs. The Watch has the built-in library in itself; of these it needs the cards, in one small file.
    private var packsDue = true
    func cardsChanged() { packsDue = true; soon() }
    private nonisolated static func parcel(_ sha: String) -> URL { .cachesDirectory.appending(path: "watch-\(sha).json") }
    /// The Watch says itself which it has. Apple's "delivered" isn't enough: an older MicroDoc there took the file and
    /// let it fall (2027-01-01). What was sent and not yet heard of isn't sent twice.
    private var sentPacks: String? {
        get { UserDefaults.standard.string(forKey: "watchPacks") }
        set { UserDefaults.standard.set(newValue, forKey: "watchPacks") }
    }

    private func sendPacks() async {
        let s = WCSession.default
        guard packsDue, let model, !KeptFile.anyUnopened, s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        packsDue = false
        let mine = model.cards.filter { PackStore.addedPack[$0.id] != nil }.sorted { $0.id < $1.id }, files = PackStore.imageURLs
        let (d, sha) = await Task.detached {
            let coder = JSONEncoder(); coder.outputFormatting = .sortedKeys
            let d = (try? coder.encode(mine.map { WatchCard($0, files) })) ?? Data("[]".utf8)
            return (d, Hash.sha256(d))
        }.value
        let has = s.receivedApplicationContext["packs"] as? String ?? ""
        guard has != sha, sentPacks != sha, !has.isEmpty || !mine.isEmpty, !s.outstandingFileTransfers.contains(where: { $0.file.metadata?["packs"] as? String == sha }) else { return }
        s.outstandingFileTransfers.forEach { $0.cancel() }
        do { try d.write(to: Self.parcel(sha), options: .atomic) } catch { return self.note("couldn't write the packs: \(error.localizedDescription)") }
        s.transferFile(Self.parcel(sha), metadata: ["packs": sha])
        self.note("sending \(mine.count) cards of your packs, \(d.count) bytes")
    }
    private func packsSent(_ sha: String, _ trouble: String?) {
        try? FileManager.default.removeItem(at: Self.parcel(sha))
        note(trouble.map { "packs not sent: \($0)" } ?? "packs delivered")
        if trouble == nil { sentPacks = sha }
    }
    /// The Watch has opened, or has taken packs in, and says which it has.
    nonisolated func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) {
        let has = c["packs"] as? String ?? ""
        Task { @MainActor in self.note("the Watch says it has packs \(has.prefix(6))"); self.sentPacks = nil; self.cardsChanged() }
    }
    nonisolated func session(_ s: WCSession, didFinish t: WCSessionFileTransfer, error: Error?) {
        guard let sha = t.file.metadata?["packs"] as? String else { return }
        let e = error?.localizedDescription
        Task { @MainActor in self.packsSent(sha, e) }
    }

    private func tell() {
        let s = WCSession.default
        guard let model, s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let h = heard, read = model.cards.map(\.id).filter { model.reading.read[$0] != nil }.sorted()
        // The same again isn't sent again: WatchConnectivity compares, and sorted words come out the same.
        let coder = JSONEncoder(); coder.outputFormatting = .sortedKeys
        guard let d = try? coder.encode(WatchMarks.Answer(read: read, name: h?.name, heard: h?.n ?? 0)) else { return }
        do { try s.updateApplicationContext(["read": d]); note("told \(read.count) read, heard \(h?.n ?? 0), \(d.count) bytes") }
        catch { note("couldn't tell: \(error.localizedDescription)") }
    }

    private func hear(_ d: Data) {
        // Right after a restart, before the first unlock, nothing of yours can be opened. Not confirmed, so it comes again.
        guard let model, !KeptFile.anyUnopened, let letter = try? JSONDecoder().decode(WatchMarks.Letter.self, from: d) else { return note("a letter it can't take now") }
        let new = letter.marks.filter { model.reading.hear($0.key, read: $0.value.read, at: Date(timeIntervalSince1970: TimeInterval($0.value.t))) }
        if !new.isEmpty { model.saveReading() }
        heard = (letter.name, max(letter.marks.values.map(\.n).max() ?? 0, heard?.name == letter.name ? heard!.n : 0))
        note("from the Watch: \(letter.marks.count), new \(new.map { "\($0.key)\($0.value.read ? " read" : " seen")" }.sorted())")
        tell()
    }

    nonisolated func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let t = "activated \(state.rawValue) \(error?.localizedDescription ?? "")"; Task { @MainActor in self.note(t); self.cardsChanged() }
    }
    nonisolated func session(_ s: WCSession, didReceiveUserInfo m: [String: Any]) {
        guard let d = m["marks"] as? Data else { return }
        Task { @MainActor in self.hear(d) }
    }
    /// The Watch app was just installed, or a Watch paired.
    nonisolated func sessionWatchStateDidChange(_ s: WCSession) { Task { @MainActor in self.cardsChanged() } }
    nonisolated func sessionDidBecomeInactive(_ s: WCSession) {}
    nonisolated func sessionDidDeactivate(_ s: WCSession) { s.activate() }

    private func note(_ s: @autoclosure () -> String) {}
}

extension WatchCard {
    /// The card with its drawing, as the Watch shows it. Photographs stay on the phone.
    init(_ c: Card, _ files: [String: URL]) {
        let svg = [c.drawing?.file, c.image.file].compactMap { $0 }.first { $0.hasSuffix(".svg") }.flatMap { files[$0] }
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap { LineDrawing($0) == nil ? nil : $0 }
        self.init(id: c.id, title: c.subject.title, category: c.category, headline: c.headline, body: c.body, turn: c.turn,
                  story: c.story?.map { .init(label: $0.label, text: $0.text) }, meaning: c.meaning, closing: c.closing,
                  svg: svg, art: svg == nil ? nil : c.drawing?.description ?? c.image.description)
    }
}

// ==== LEGO END: 52 Watch Link (Hears What You Read on the Watch, Tells It What You've Read, Sends Your Packs) ====
