//  CloudCopy.swift — your reading history and the packs you added, also in your own iCloud, if
//  you turn that on (owner, 2027-01-01; docs/ICLOUD_PLAN.md). How notes from several devices are
//  combined is in Combining.swift; this file only carries them to Apple's CloudKit and back.

import CloudKit
import Network
import Observation
import UIKit

// ==== LEGO START: 43 The iCloud Copy (Off Until You Turn It On) ====

@MainActor @Observable
final class CloudCopy {
    static let shared = CloudCopy()

    /// Whoever builds the public source has no container of Mark's: then iCloud isn't offered at all.
    static let containerID = Bundle.main.object(forInfoDictionaryKey: "MDCloudContainer") as? String ?? ""
    static var isOffered: Bool { !containerID.isEmpty }

    enum Notice: String, Codable { case copyDeleted, otherAccount, notDeleted }
    /// What this device remembers about the copy. Until iCloud is turned on there is no such file.
    private struct Kept: Codable {
        struct Pack: Codable { var sha = ""; var record = ""; var sentFile = "" }
        var on = false
        var hardware: String?
        var user: String?                                    // whose iCloud, as Apple's code for this app
        var engine: CKSyncEngine.State.Serialization?        // Apple's own bookkeeping
        var zoneThere = false                                // a copy is there, as far as we know
        var lastCopied: Date?
        var notice: Notice?
        var packs: [String: Pack] = [:]                      // what of each pack is already in the notes
    }

    private var kept = Kept()
    private(set) var notes: Notes?
    private(set) var busy = false
    private(set) var signedIn = true
    private(set) var full = false
    private(set) var online = true
    /// Just turned on, and a copy was there already.
    private(set) var broughtTogether = false
    private var arrivedCount = 0
    /// Just turned on: the copy we knew may have been deleted since, from another device. Then a new one is made.
    @ObservationIgnored private var makeZone = false
    @ObservationIgnored private var wantsPlace = false       // a new device, still to hear where the last one was

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private let line = CloudLine()
    @ObservationIgnored private var inFlight: [String: Data] = [:]
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var packsLooked = false      // the added packs are compared with the notes
    @ObservationIgnored private var askedFor: Set<String> = []
    @ObservationIgnored private let network = NWPathMonitor()

    var isOn: Bool { kept.on }
    var copyIsThere: Bool { kept.zoneThere }
    var lastCopied: Date? { kept.lastCopied }
    var notice: Notice? { kept.notice }
    var cardsRead: Int { notes.map { n in let f = n.fresh, now = Notes.second(Date()); return n.cards.values.filter { $0.shown(fresh: f, now: now).read != nil }.count } ?? 0 }
    /// Another device has a newer MicroDoc, whose notes this one can't read.
    var needsUpdate: Bool { notes?.newer.isEmpty == false }
    var packCount: Int { notes?.packs.values.filter(\.isHere).count ?? 0 }

    // MARK: Files

    private static let folder = PackStore.root.appendingPathComponent("icloud", isDirectory: true)
    private static let notesURL = folder.appendingPathComponent("notes.json"), keptURL = folder.appendingPathComponent("copy.json")
    private static let fields = folder.appendingPathComponent("records", isDirectory: true)
    private static let zone = CKRecordZone.ID(zoneName: "MicroDoc")
    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()

    private func write<T: Encodable>(_ t: T, _ url: URL) {
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try KeptFile.save(Self.encoder.encode(t), url)
        } catch { NSLog("MicroDoc: %@ not saved: %@", url.lastPathComponent, "\(error)") }
    }
    private func keep() { write(kept, Self.keptURL) }
    private func keepNotes() { if let notes { write(notes, Self.notesURL) } }

    /// A name for this copy of MicroDoc in the notes: made up, and new with every installation.
    private static func newName() -> String { String(UUID().uuidString.lowercased().filter { $0 != "-" }.prefix(12)) }
    /// Tells only whether the files have come to another device with a backup; it stays here.
    private static var hardware: String? { UIDevice.current.identifierForVendor.map { Hash.sha256(Data($0.uuidString.utf8)) } }

    // MARK: The app's day

    func start(_ m: AppModel) {
        model = m
        PackStore.changed = { [weak self] in self?.packsLooked = false; self?.soon() }
        guard Self.isOffered else { return }
        let k = KeptFile.load(Kept.self, Self.keptURL), n = KeptFile.load(Notes.self, Self.notesURL)
        // There, but not to be opened before the phone is first unlocked: AppModel.readAgain comes back here.
        guard !KeptFile.isUnopened(ReadingState.fileURL), !KeptFile.isUnopened(Self.keptURL), !KeptFile.isUnopened(Self.notesURL), k != nil || n != nil else { return }
        kept = k ?? Kept(); notes = n
        if n == nil { newNotes() }
        if k == nil { kept.hardware = Self.hardware }
        if notes?.updated() == true { kept.engine = nil }        // everything is fetched again
        if m.reading.notesName == nil, let me = notes?.me {
            // The reading marks were lost, and the notes weren't: what you read comes back out of them.
            m.reading.notesName = me
            settle(); notes?.show(in: &m.reading, now: Notes.second(Date())); m.reading.save()
            if let place = notes?.devices[me]?.place { m.start(at: place.card, order: place.order) }
            if !Welcome.isDue(m.reading) { m.welcomePage = nil }
        }
        if let h = Self.hardware, kept.hardware != h {
            notes?.moved(to: Self.newName(), &m.reading); kept.hardware = h; kept.engine = nil
            m.reading.save()
        }
        keepNotes(); keep()
        if kept.on { connect() }
    }

    /// Empty notes, the first time or because they were lost: everything in the marks goes into
    /// them, and everything in iCloud is fetched again. The name stays, so nothing counts twice.
    private func newNotes() {
        guard let m = model else { return }
        let me = m.reading.notesName ?? Self.newName()
        notes = Notes(me: me); m.reading.notesName = me; m.reading.touched = nil
        kept.engine = nil; kept.packs = [:]; packsLooked = false; kept.hardware = Self.hardware
        forgetSent(); settle()
    }

    /// Something was read or changed. Written down and sent a little later, several things at once.
    func soon() {
        guard notes != nil, waiting == nil else { return }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, !Task.isCancelled else { return }
            waiting = nil; settle(); push()
        }
    }

    /// MicroDoc is being left: what you read goes now, if there is a connection.
    func leaving() {
        guard notes != nil else { return }
        waiting?.cancel(); waiting = nil
        takePlace(); settle(); push()
        guard let engine, kept.on, notes?.unsent.isEmpty == false else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        func done() { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        task = UIApplication.shared.beginBackgroundTask { done() }
        Task { try? await engine.sendChanges(); done() }
    }

    private func takePlace() {
        guard !wantsPlace, let r = model?.reading else { return }
        notes?.takePlace(r.lastCardID, order: r.orderSeed, now: Notes.second(Date()))
    }

    func opened() {
        guard kept.on else { return }
        askedFor = []
        if kept.notice == .notDeleted { kept.notice = nil; keep() }
        Task {
            await lookAtAccount()
            guard let engine, signedIn else { return }
            try? await engine.fetchChanges()
            matchPacks(); push()
        }
    }

    // MARK: On and off

    func turnOn() async {
        guard Self.isOffered, !kept.on, let m = model else { return }
        kept.on = true; kept.notice = nil; kept.engine = nil; full = false; broughtTogether = false; makeZone = true
        forgetSent()
        wantsPlace = m.reading.read.isEmpty && (m.reading.seen ?? [:]).isEmpty && (m.reading.cleared ?? [:]).isEmpty
        if notes == nil { newNotes() }
        takePlace(); settle(); notes?.sendEverything(); keepNotes(); keep()
        busy = true; defer { busy = false }
        await lookAtAccount()
        guard kept.on else { return }
        arrivedCount = 0
        connect()
        guard signedIn, let engine else { return }
        try? await engine.fetchChanges()
        broughtTogether = arrivedCount > 0
        settle(); push()
        try? await engine.sendChanges()
    }

    /// Nothing on this device changes either way.
    func turnOff() {
        settle(); disconnect(); kept.on = false; keep()
    }

    /// The copy goes, here and for every other device. If that can't be done now, nothing changes.
    func deleteCopy() async {
        busy = true; defer { busy = false }
        settle()
        do {
            let db = CKContainer(identifier: Self.containerID).privateCloudDatabase
            let (_, gone) = try await db.modifyRecordZones(saving: [], deleting: [Self.zone])
            if case .failure(let error)? = gone[Self.zone], (error as? CKError)?.code != .zoneNotFound, (error as? CKError)?.code != .userDeletedZone { throw error }
            copyIsGone(nil)
        } catch {
            NSLog("MicroDoc: the iCloud copy wasn't deleted: %@", "\(error)")
            kept.notice = .notDeleted; keep()
        }
    }

    private func copyIsGone(_ why: Notice?) {
        disconnect(); kept.on = false; kept.zoneThere = false; kept.lastCopied = nil; kept.notice = why
        forgetSent(); keep()
    }

    private func disconnect() {
        let old = engine; engine = nil; kept.engine = nil; inFlight = [:]; broughtTogether = false; full = false
        // Detached: this can be running inside the engine's own event, and there iOS 18 stops the app for it (found on
        // the XR, 2027-01-01). A plain Task still counts as inside.
        if let old { Task.detached { await old.cancelOperations() } }
    }
    /// What Apple's records looked like when we last saw them, no longer true.
    private func forgetSent() {
        try? FileManager.default.removeItem(at: Self.fields)
        for id in kept.packs.keys { kept.packs[id]!.sentFile = "" }
    }

    private func lookAtAccount() async {
        let box = CKContainer(identifier: Self.containerID)
        guard let status = try? await box.accountStatus(), status != .couldNotDetermine, status != .temporarilyUnavailable else { return }
        signedIn = status == .available
        if signedIn, let id = try? await box.userRecordID() { isUser(id.recordName) }
    }
    private func isUser(_ name: String) {
        signedIn = true
        if let old = kept.user, old != name, kept.notice != .otherAccount, kept.zoneThere || kept.lastCopied != nil {
            // Somebody else's iCloud: nothing of yours goes there unless you turn it on again.
            disconnect(); kept.on = false; kept.zoneThere = false; kept.lastCopied = nil; kept.notice = .otherAccount; forgetSent()
        }
        if kept.user != name { kept.user = name; keep() }
    }

    private func connect() {
        if network.pathUpdateHandler == nil {
            network.pathUpdateHandler = { path in let up = path.status == .satisfied; Task { @MainActor in CloudCopy.shared.online = up } }
            network.start(queue: .global(qos: .utility))
        }
        engine = CKSyncEngine(.init(database: CKContainer(identifier: Self.containerID).privateCloudDatabase, stateSerialization: kept.engine, delegate: line))
    }

    // MARK: From the reading marks and packs into the notes

    /// Everything you did since the last time goes into the notes. The notes are saved first: if
    /// MicroDoc is closed in between, the same is simply taken again.
    private func settle() {
        guard let m = model, var n = notes else { return }
        let now = Notes.second(Date())
        n.take(&m.reading, now: now)
        if !packsLooked {
            packsLooked = true
            for p in newestPacks() {
                let id = p.packID.lowercased()
                if kept.packs[id]?.sha != p.fileSHA256 {
                    n.packAdded(id, version: p.version, sha: p.fileSHA256, title: p.title, now: now)
                    kept.packs[id, default: .init()].sha = p.fileSHA256
                }
                let record = bundle(p).flatMap { try? Self.recordEncoder.encode($0) }.map(Hash.sha256) ?? ""
                if kept.packs[id]?.record != record { n.packRecordGrew(id, now: now); kept.packs[id]!.record = record }
            }
        }
        notes = n; keepNotes(); keep(); m.reading.save()
    }

    private func newestPacks() -> [InstalledPack] {
        Dictionary(grouping: PackStore.installed().filter { $0.packID != Library.seedPackID }) { $0.packID.lowercased() }.values.compactMap { $0.max { $0.version < $1.version } }
    }

    /// You took a pack out: so it goes from your other devices too.
    func packRemoved(_ id: String) {
        guard notes != nil else { return }
        settle()
        notes?.packRemoved(id); kept.packs[id] = nil; keepNotes(); keep(); soon()
    }

    /// What is known about a pack, as one file: its checks, and its cards as they first arrived.
    private struct PackPapers: Codable { var record: PackRecord?; var original: Data? }
    private static let recordEncoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .sortedKeys; return e }()
    private func bundle(_ p: InstalledPack) -> PackPapers? {
        var record = PackRecord.load(p.packID)
        // Who wrote it is known here from the asking; another device learns it from the record.
        if let who = model?.making.first(where: { $0.packID == p.packID.lowercased() })?.writtenBy, record?.credits?.writtenBy == nil {
            var r = record ?? PackRecord(packID: p.packID, title: p.title); var c = r.credits ?? PackCredits()
            c.writtenBy = who; r.credits = c; record = r
        }
        let original = try? Data(contentsOf: PackRecord.originalURL(p.packID))
        return record == nil && original == nil ? nil : PackPapers(record: record, original: original)
    }

    // MARK: Out to iCloud

    private func push() {
        guard kept.on, signedIn, let engine, let notes else { return }
        if !kept.zoneThere || makeZone { engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))]) }
        engine.state.add(pendingRecordZoneChanges: notes.unsent.map { .saveRecord(CKRecord.ID(recordName: $0, zoneID: Self.zone)) })
    }

    /// One record, as it is now. Marks go encrypted; files are encrypted by Apple.
    fileprivate func record(_ id: CKRecord.ID) -> CKRecord? {
        let name = id.recordName
        guard let notes, notes.unsent.contains(name), let data = notes.payload(name) else { return nil }
        let record = savedFields(name) ?? CKRecord(recordType: name.hasPrefix("card-") ? "Card" : name.hasPrefix("pack-") ? "Pack" : "Device", recordID: id)
        record.encryptedValues["note"] = data as NSData
        if case .pack(let pack) = Notes.kind(name), let n = notes.packs[pack] {
            if !n.isHere { record["file"] = nil; record["papers"] = nil }
            else if let p = newestPacks().first(where: { $0.packID.lowercased() == pack }), p.fileSHA256 == n.file.sha {
                if kept.packs[pack]?.sentFile != n.file.sha { record["file"] = CKAsset(fileURL: PackStore.packFile(p.id)) }
                if let b = bundle(p), let d = try? Self.recordEncoder.encode(b) {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("papers-\(pack).json")
                    if (try? d.write(to: url)) != nil { record["papers"] = CKAsset(fileURL: url) }
                }
            }
        }
        inFlight[name] = data
        return record
    }

    private func savedFields(_ name: String) -> CKRecord? {
        guard let d = try? Data(contentsOf: Self.fields.appendingPathComponent(name)), let c = try? NSKeyedUnarchiver(forReadingFrom: d) else { return nil }
        c.requiresSecureCoding = true
        defer { c.finishDecoding() }
        return CKRecord(coder: c)
    }
    private func saveFields(_ r: CKRecord) {
        let c = NSKeyedArchiver(requiringSecureCoding: true); r.encodeSystemFields(with: c); c.finishEncoding()
        try? FileManager.default.createDirectory(at: Self.fields, withIntermediateDirectories: true)
        try? c.encodedData.write(to: Self.fields.appendingPathComponent(r.recordID.recordName), options: .atomic)
    }

    // MARK: In from iCloud

    struct Arrived { let name: String, note: Data, received: Int; var file: URL?, papers: URL? }

    /// Notes from another device. Yours are brought up to date first, so that nothing is lost.
    func arrived(_ list: [Arrived]) {
        guard !list.isEmpty, let m = model, notes != nil else { return }
        settle()
        let updatedBefore = m.reading.updated?.count ?? 0
        var files: [String: URL] = [:]
        for a in list {
            guard notes!.receive(a.name, a.note, received: a.received) else { continue }     // from a newer MicroDoc: left alone
            if case .pack(let id) = Notes.kind(a.name) {
                if let f = a.file { files[id] = f }
                if let f = a.papers { take(papers: f, for: id) }
            }
        }
        arrivedCount += list.count
        keepNotes()
        matchPacks(files)
        notes!.show(in: &m.reading, now: Notes.second(Date())); m.reading.save()
        if m.reading.updated?.count ?? 0 > updatedBefore { m.bringBackUpdated() }
        if wantsPlace, let place = notes?.latestPlace { wantsPlace = false; m.start(at: place.card, order: place.order) }
        // What was gathered here first goes out too; without this it waited, saying "Copying…", until the next page.
        if notes?.unsent.isEmpty == false { soon() }
    }

    @ObservationIgnored private var papers: [String: PackPapers] = [:]
    private func take(papers url: URL, for id: String) {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: url), let p = try? d.decode(PackPapers.self, from: data) { papers[id] = p }
    }
    /// The checks of both devices, joined, once the pack itself is here.
    private func joinPapers(_ p: InstalledPack) {
        let id = p.packID.lowercased()
        guard let theirs = papers.removeValue(forKey: id) else { return }
        if let r = theirs.record { try? (PackRecord.load(p.packID).map { PackRecord.joined($0, r) } ?? r).save() }
        if let o = theirs.original { try? PackRecord.keepOriginal(o, packID: p.packID) }
        // Nothing to send back, if theirs held everything ours does.
        if let both = bundle(p).flatMap({ try? Self.recordEncoder.encode($0) }), both == (try? Self.recordEncoder.encode(theirs)) { kept.packs[id]?.record = Hash.sha256(both) }
    }

    /// Make the packs on this device the ones in the notes: put in what is new, take out what was removed.
    private func matchPacks(_ files: [String: URL] = [:]) {
        guard let m = model, let n = notes else { return }
        var changed = false
        for (id, note) in n.packs {
            let have = newestPacks().first { $0.packID.lowercased() == id }
            if !note.isHere {
                guard let have, m.asking[id] == nil else { continue }
                PackStore.remove(packID: have.packID); m.forgetMaking(id); kept.packs[id] = nil; changed = true
                continue
            }
            if have?.fileSHA256 != note.file.sha, kept.packs[id]?.sha != note.file.sha || have != nil {
                guard let file = files[id] else { askFor(id); continue }
                do {
                    let preview = try PackStore.stage(file, against: m.cards, replacing: true)
                    guard preview.manifest.pack_id.lowercased() == id, preview.fileSHA256 == note.file.sha else { PackStore.discard(preview); continue }
                    do { try PackStore.commit(preview, applyRevisions: true, replacing: true) } catch { PackStore.discard(preview); throw error }
                    // Removed elsewhere and added again in an older version: the newer one's checks go with it.
                    if let have, have.version > preview.manifest.pack_version { try? FileManager.default.removeItem(at: PackRecord.folder(have.packID)) }
                    kept.packs[id, default: .init()].sha = note.file.sha; kept.packs[id]!.sentFile = note.file.sha
                    changed = true
                } catch { NSLog("MicroDoc: pack %@ from iCloud not added: %@", id, error.localizedDescription) }
            }
            if let now = newestPacks().first(where: { $0.packID.lowercased() == id }) { joinPapers(now) }
        }
        keep()
        if changed { m.packsArrived() }
    }

    /// A pack is in the notes but its file didn't come, or couldn't be added: once more, each time MicroDoc is opened.
    private func askFor(_ id: String) {
        guard kept.on, engine != nil, askedFor.insert(id).inserted else { return }
        Task {
            let name = Notes.packName(id)
            guard let r = try? await CKContainer(identifier: Self.containerID).privateCloudDatabase.record(for: CKRecord.ID(recordName: name, zoneID: Self.zone)),
                  let a = Self.read(r) else { return }
            arrived([a])
        }
    }

    private static func read(_ r: CKRecord) -> Arrived? {
        let d = r.encryptedValues["note"] as? Data ?? Data()      // none: nothing this version knows, so it is left alone
        return Arrived(name: r.recordID.recordName, note: d, received: Notes.second(r.modificationDate ?? Date()),
                       file: (r["file"] as? CKAsset)?.fileURL, papers: (r["papers"] as? CKAsset)?.fileURL)
    }

    // MARK: What Apple's engine tells

    fileprivate func handle(_ event: CKSyncEngine.Event, _ from: CKSyncEngine) {
        guard from === engine else { return }
        switch event {
        case .stateUpdate(let e): kept.engine = e.stateSerialization; keep()
        case .accountChange(let e):
            switch e.changeType {
            case .signIn(let now): isUser(now.recordName)
            case .signOut: signedIn = false
            case .switchAccounts(_, let now): isUser(now.recordName)
            @unknown default: break
            }
        case .fetchedDatabaseChanges(let e):
            if e.modifications.contains(where: { $0.zoneID == Self.zone }) { kept.zoneThere = true; keep() }
            // Just turned on, Apple still tells of a copy deleted earlier: ours is on its way.
            for gone in e.deletions where gone.zoneID == Self.zone && !makeZone {
                if gone.reason == .encryptedDataReset { makeAgain() } else { copyIsGone(.copyDeleted) }
            }
        case .fetchedRecordZoneChanges(let e):
            let records = e.modifications.map(\.record)
            arrived(records.compactMap(Self.read))
            // Not those that were left alone: without these fields Apple refuses any attempt to write over them.
            for r in records where notes?.newer.contains(r.recordID.recordName) == false { saveFields(r) }
        case .sentDatabaseChanges(let e):
            if e.savedZones.contains(where: { $0.zoneID == Self.zone }) { kept.zoneThere = true; makeZone = false; keep() }
            for f in e.failedZoneSaves { trouble(f.error) }
        case .sentRecordZoneChanges(let e): sent(e, from)
        case .didFetchChanges, .didSendChanges:
            if notes?.unsent.isEmpty == true, kept.zoneThere { kept.lastCopied = Date(); keep() }
        default: break
        }
    }

    private func sent(_ e: CKSyncEngine.Event.SentRecordZoneChanges, _ from: CKSyncEngine) {
        for r in e.savedRecords {
            let name = r.recordID.recordName
            saveFields(r)
            if let d = inFlight.removeValue(forKey: name) { notes?.sent(name, d) }
            if case .pack(let id) = Notes.kind(name), let n = notes?.packs[id], n.isHere, r["file"] is CKAsset { kept.packs[id]?.sentFile = n.file.sha }
        }
        if !e.savedRecords.isEmpty { kept.lastCopied = Date(); full = false }
        var again: [CKRecord.ID] = [], refused: [CKRecord] = []
        for f in e.failedRecordSaves {
            let id = f.record.recordID
            inFlight[id.recordName] = nil
            switch f.error.code {
            case .serverRecordChanged:      // another device was first: take in what it says, then send both
                if let theirs = f.error.serverRecord { refused.append(theirs) }
            case .zoneNotFound, .userDeletedZone:
                if kept.zoneThere, !makeZone { return copyIsGone(.copyDeleted) }      // it was there, and someone deleted it
                from.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))]); again.append(id)
            case .unknownItem: try? FileManager.default.removeItem(at: Self.fields.appendingPathComponent(id.recordName)); again.append(id)
            default: trouble(f.error)       // stays unsent, and is offered again the next time MicroDoc is opened
            }
        }
        arrived(refused.compactMap(Self.read))
        for theirs in refused {
            let name = theirs.recordID.recordName
            if notes?.newer.contains(name) == false { saveFields(theirs) }
            if notes?.unsent.contains(name) == true { again.append(theirs.recordID) }
        }
        from.state.add(pendingRecordZoneChanges: again.map { .saveRecord($0) })
        keepNotes(); keep()
    }

    private func trouble(_ e: CKError) {
        if e.code == .quotaExceeded { full = true }
        NSLog("MicroDoc: iCloud said %d: %@", e.code.rawValue, e.localizedDescription)
    }

    /// The person reset their encrypted data, and Apple lost the copy: this device makes it again.
    private func makeAgain() {
        kept.zoneThere = false; forgetSent(); notes?.sendEverything(); keepNotes(); keep(); push()
    }

}

/// Apple's engine calls from its own thread; everything is handed to the app's.
private final class CloudLine: CKSyncEngineDelegate, Sendable {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async { await CloudCopy.shared.handle(event, syncEngine) }
    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { id in
            let r = await CloudCopy.shared.record(id)
            if r == nil { syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)]) }
            return r
        }
    }
}

// ==== LEGO END: 43 The iCloud Copy (Off Until You Turn It On) ====
