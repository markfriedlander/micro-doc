//  DirectLine.swift — asking an AI from inside MicroDoc, with no copying. Each person
//  signs in as themselves; Claude with their own API key, which Anthropic bills.
//  MicroDoc has no account, no key and no server of its own.

import BackgroundTasks
import Foundation
import Security
import UIKit

// ==== LEGO START: 31 Your AIs (Keychain, Sign-In, Claude Key) ====

/// Secrets live in the Keychain, on this phone only, and are never written anywhere else.
enum Vault {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "MicroDoc", kSecAttrAccount as String: name]
    }
    static func save(_ data: Data, as name: String) throws {
        SecItemDelete(query(name) as CFDictionary)
        var q = query(name)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly   // an answer may arrive while the phone is locked
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw DirectError.other("The Keychain refused to keep the sign-in (\(status)).") }
    }
    static func load(_ name: String) -> Data? {
        var q = query(name), out: CFTypeRef?
        q[kSecReturnData as String] = true
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }
}

/// The AIs MicroDoc can ask by itself.
enum AI: String, Codable, CaseIterable {
    case claude = "Claude"

    static let usual = allCases[0]
    /// Every other AI works by copying and pasting.
    static let another = "ChatGPT or another AI"
    /// Signed in, or its key is here.
    @MainActor var isReady: Bool {
        switch self {
        case .claude: return ClaudeAccount.shared.hasKey
        }
    }
    /// What lets a question through: a pass or the key.
    @MainActor func secret() async throws -> String {
        switch self {
        case .claude: guard let key = ClaudeAccount.key else { throw DirectError.signedOut }; return key
        }
    }
    /// How its models call themselves, for telling who wrote a pack.
    var names: String {
        switch self {
        case .claude: return "Claude|Anthropic"
        }
    }
    /// The model MicroDoc was tested with, and the one measured run of it: seconds and dollars
    /// per card, from ten cards (2026-12-27).
    var tested: (id: String, kind: String, name: String, seconds: Double, dollars: Double) {
        switch self {
        case .claude: return ("claude-opus-5-6", "-opus-", "Claude Opus 5.6", 39.1, 0.218)
        }
    }
}

enum DirectError: LocalizedError, Codable, Equatable {
    case signedOut, limit, noCredit, offline, cutOff, canceled
    case other(String)
    var errorDescription: String? { words(.usual) }
    func words(_ ai: AI) -> String? {
        switch self {
        case .signedOut: return "Anthropic no longer accepts your key. It may have expired. Put in a new one under Your AIs."
        case .limit: return "Your key has reached its limit for now. Nothing is lost. Read the cards as they are, or ask again later."
        case .noCredit: return "Your Anthropic account is out of credit. Add some at platform.claude.com, then ask again."
        case .offline: return "\(ai.rawValue) couldn\u{2019}t be reached. Check your connection and ask again."
        case .cutOff: return "The answer was cut off before it was finished, so nothing was changed. Ask again when you like."
        case .canceled: return nil
        case .other(let s): return s
        }
    }
}

/// The person's own Anthropic key. Anthropic bills it for each question.
@MainActor
@Observable
final class ClaudeAccount {
    static let shared = ClaudeAccount()
    static let keysURL = URL(string: "https://platform.claude.com/keys/api-keys")!
    /// Enough to tell one key from another, never the key.
    private(set) var ending: String?
    var hasKey: Bool { ending != nil }

    private init() { ending = Self.key.map { String($0.suffix(4)) } }
    nonisolated static var key: String? { Vault.load("claude").flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 } }

    /// Try the key first (listing the models is free), so a wrong one never replaces a good one.
    func keep(_ typed: String) async throws {
        let key = typed.filter { !$0.isWhitespace }
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models")!)
        r.setValue(key, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        guard let (_, answer) = try? await URLSession.shared.data(for: r) else { throw DirectError.offline }
        switch (answer as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: try Vault.save(Data(key.utf8), as: "claude"); ending = String(key.suffix(4))
        case 401, 403: throw DirectError.other("Anthropic didn\u{2019}t accept that key. Check that you copied all of it.")
        case let n: throw DirectError.other("Anthropic couldn\u{2019}t check the key just now (\(n)). Try again in a while.")
        }
    }
    func remove() { try? Vault.save(Data(), as: "claude"); ending = nil }

    /// The models the key may use, newest first, leaving out those too old for the web tools a check needs.
    func models() async throws -> [AIModel] {
        guard let key = Self.key else { throw DirectError.signedOut }
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
        r.setValue(key, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        guard let (d, answer) = try? await URLSession.shared.data(for: r) else { throw DirectError.offline }
        let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AskReply.problem(String(decoding: d, as: UTF8.self), status, .claude) }
        let all = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return all.compactMap { m in
            guard let id = m["id"] as? String else { return nil }
            let n = id.split(separator: "-").compactMap { $0.count < 3 ? Int($0) : nil }       // claude-opus-5-6 → 5, 6
            guard let big = n.first, big > 4 || (big == 4 && n.count > 1 && n[1] >= 6) else { return nil }
            return AIModel(id: id, name: m["display_name"] as? String ?? id)
        }
    }
}

struct AIModel: Codable, Hashable { let id: String; let name: String }

/// Which model answers. The person may choose any their own account offers; until they do,
/// MicroDoc picks: the one it was tested with while it is offered, then the newest of the
/// same kind, then whatever comes first. So a retired model never stops it.
@MainActor
@Observable
final class ModelChoice {
    static let shared = ModelChoice()
    private(set) var offered: [AI: [AIModel]] = [:]
    private var chosen: [AI: String] = [:]

    private init() {
        for ai in AI.allCases {
            chosen[ai] = UserDefaults.standard.string(forKey: "model.\(ai.rawValue)")
            offered[ai] = UserDefaults.standard.data(forKey: "models.\(ai.rawValue)").flatMap { try? JSONDecoder().decode([AIModel].self, from: $0) }
        }
    }
    func choice(_ ai: AI) -> String? { chosen[ai] }
    func choose(_ id: String?, _ ai: AI) { chosen[ai] = id; UserDefaults.standard.set(id, forKey: "model.\(ai.rawValue)") }

    /// Ask the account what it offers now.
    func refresh(_ ai: AI) async throws {
        let list: [AIModel]
        switch ai {
        case .claude:
            list = try await ClaudeAccount.shared.models()
            guard !list.isEmpty else { throw DirectError.other("Anthropic offered no model for this key.") }
        }
        offered[ai] = list
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "models.\(ai.rawValue)")
    }
    func automatic(_ ai: AI) -> AIModel {
        let list = offered[ai] ?? [], t = ai.tested
        return list.first { $0.id == t.id } ?? list.first { $0.id.contains(t.kind) } ?? list.first
            ?? AIModel(id: t.id, name: t.name)
    }
    func model(_ ai: AI) -> AIModel { offered[ai]?.first { $0.id == chosen[ai] } ?? automatic(ai) }
}

// ==== LEGO END: 31 Your AIs (Keychain, Sign-In, Claude Key) ====



// ==== LEGO START: 32 The Direct Ask (A Long Question That Survives a Locked Phone) ====

/// What an AI sent back, read from its stream of events.
struct AskReply {
    var text: String?            // the whole answer, only if it was finished
    var searches = 0
    var error: DirectError?
    var ai = AI.usual
    var seconds = 0.0            // from asking to the last word
    var pages: [String] = []     // and the pages it had opened
    var partial: String?         // what had been written when it was broken off
    var dollars = 0.0            // what it cost, when it is billed by use

    static func problem(_ words: String, _ status: Int, _ ai: AI = .usual) -> DirectError {
        if words.contains("credit balance") || words.contains("billing_error") { return .noCredit }
        if words.contains("authentication_error") { return .signedOut }
        if status == 429 || words.contains("usage_limit") || words.contains("rate_limit") { return .limit }
        if status == 401 { return .signedOut }
        if status >= 500 { return .other("\(ai.rawValue) is having trouble at the moment. Ask again later.") }
        return .other("\(ai.rawValue) couldn\u{2019}t do it this time\(status > 0 ? " (\(status))" : ""). Ask again later.")
    }
}

/// Where a check has got to, read only from what the AI has actually sent back.
struct AskWatch: Equatable {
    enum Step: Int, Comparable { case sending, reading, looking, writing, opening
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue } }
    var step = Step.sending
    var searches = 0
    var query: String?                   // what it looked up last, in its own words
    var doing: String?                   // what it is at when it isn't searching
    var pieces = 0                       // real pieces so far; a server's "still here" isn't one
    private var tool = false, typed = "" // Claude's search terms arrive in pieces
    private var said = 0
    var cards = 0                        // finished ones, when it is writing a pack
    private var last = ""
    static func == (a: AskWatch, b: AskWatch) -> Bool { a.step == b.step && a.searches == b.searches && a.query == b.query && a.cards == b.cards && a.doing == b.doing }

    mutating func take(_ line: Data) {
        guard line.starts(with: Data("data: ".utf8)),
              let e = try? JSONSerialization.jsonObject(with: line.dropFirst(6)) as? [String: Any], let kind = e["type"] as? String else { return }
        guard kind != "ping" else { return }
        pieces += 1
        step = max(step, .reading)
        switch kind {
        case "content_block_start":
            let b = e["content_block"] as? [String: Any] ?? [:], name = b["name"] as? String
            tool = b["type"] as? String == "server_tool_use" && (name == "web_search" || name == "web_fetch")
            typed = ""; said = 0
            if b["type"] as? String == "thinking" { doing = "Thinking it over" }
            if b["type"] as? String == "server_tool_use", name == "code_execution" { doing = searches > 0 ? "Going through what it found" : "Getting ready" }
            if tool { looked((b["input"] as? [String: Any])?["query"] as? String) }
        case "content_block_delta":
            let d = e["delta"] as? [String: Any] ?? [:]
            if tool { typed += d["partial_json"] as? String ?? "" }
            wrote(d["text"] as? String)
        case "content_block_stop":
            if tool, let i = try? JSONSerialization.jsonObject(with: Data(typed.utf8)) as? [String: Any], let q = i["query"] as? String { query = q }
            tool = false
        default: break
        }
    }
    private mutating func looked(_ q: String?) { searches += 1; step = .looking; doing = nil; if let q { query = q } }
    /// For the lock screen.
    var words: String {
        switch step {
        case .sending: return "Sending the cards"
        case .reading: return "Reading the cards"
        case .looking: return doing ?? "Looking things up: \(searches) so far"
        case .writing: return "Writing its answer"
        case .opening: return "Opening the pages it points to"
        }
    }
    var writingWords: String {
        switch step {
        case .sending, .reading: return "Reading your request"
        case .looking: return words
        case .writing, .opening: return "Writing the cards: \(cards) so far"
        }
    }
    /// A remark between two searches isn't the answer yet.
    private mutating func wrote(_ t: String?) {
        said += t?.count ?? 0
        if said > 300 { step = .writing }
        guard let t else { return }
        last += t
        while let r = last.range(of: "</card>") { cards += 1; last = String(last[r.upperBound...]) }
        last = String(last.suffix(6))
    }
}

/// One stretch of Claude's answer, put back together from its stream. A long answer can
/// pause ("pause_turn"); it goes on when it is sent back exactly as it came.
struct ClaudeStretch {
    var blocks: [[String: Any]] = []
    var usage: [String: Double] = [:]
    var searches = 0.0
    var stop: String?
    var container: String?
    var fault: String?
    var text: String { blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined() }

    var model = ""
    /// Dollars per million tokens (in, cache written, cache read, out), and per search: Anthropic's
    /// prices, 2026-12. A model that isn't here gives no cost, rather than a wrong one.
    private static let prices: [(String, [Double])] = [("claude-opus-5-6", [4, 5, 0.2, 20]), ("claude-opus-5-5", [4, 5, 0.2, 20]),
                                                       ("claude-sonnet-5-6", [2, 2.5, 0.1, 10]), ("claude-sonnet-5-5", [2, 2.5, 0.1, 10])]
    private static let kinds = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
    var dollars: Double {
        guard let p = Self.prices.first(where: { model.hasPrefix($0.0) })?.1 else { return 0 }
        return zip(Self.kinds, p).reduce(searches * 0.01) { $0 + (usage[$1.0] ?? 0) * $1.1 / 1_000_000 }
    }

    init(_ stream: Data) {
        var parts: [Int: String] = [:]
        for line in String(decoding: stream, as: UTF8.self).split(separator: "\n") where line.hasPrefix("data: ") {
            guard let e = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any], let kind = e["type"] as? String else { continue }
            let n = e["index"] as? Int ?? 0
            switch kind {
            case "message_start":
                let m = e["message"] as? [String: Any] ?? [:]
                blocks = []; parts = [:]                     // iOS may have started the transfer over
                model = m["model"] as? String ?? model
                note(m["usage"]); container = (m["container"] as? [String: Any])?["id"] as? String
            case "content_block_start": blocks.append(e["content_block"] as? [String: Any] ?? [:])
            case "content_block_delta":
                guard blocks.indices.contains(n), let d = e["delta"] as? [String: Any] else { continue }
                func add(_ key: String) { blocks[n][key] = (blocks[n][key] as? String ?? "") + (d[key] as? String ?? "") }
                switch d["type"] as? String {
                case "text_delta": add("text")
                case "thinking_delta": add("thinking")
                case "signature_delta": blocks[n]["signature"] = d["signature"]
                case "input_json_delta": parts[n, default: ""] += d["partial_json"] as? String ?? ""
                case "citations_delta": blocks[n]["citations"] = (blocks[n]["citations"] as? [Any] ?? []) + [d["citation"] as Any]
                default: break
                }
            case "content_block_stop":
                if let p = parts[n], !p.isEmpty, blocks.indices.contains(n) { blocks[n]["input"] = try? JSONSerialization.jsonObject(with: Data(p.utf8)) }
            case "message_delta":
                note(e["usage"])
                let d = e["delta"] as? [String: Any]
                stop = d?["stop_reason"] as? String
                container = (d?["container"] as? [String: Any])?["id"] as? String ?? container
            case "error": fault = String(line)
            default: break
            }
        }
    }
    private mutating func note(_ u: Any?) {
        guard let u = u as? [String: Any] else { return }
        for k in Self.kinds { if let v = u[k] as? Double { usage[k] = v } }
        if let n = (u["server_tool_use"] as? [String: Any])?["web_search_requests"] as? Double { searches = n }
    }
}

/// Keeps MicroDoc running after you leave it or lock the phone, for as long as a check takes:
/// iOS 26's job "started by a person, finished in the background". iOS shows it on the lock
/// screen, with our words and a way to stop it, and ends jobs that show no progress.
/// (Until 2026-12-28 iOS itself carried the question, as a background upload. It hands over
/// nothing before the last byte, so the count never moved, and a real check never came back.)
@MainActor
final class Carrier {
    static let shared = Carrier()
    private struct Ride { var task: Any?; var title: String; var words: String; var usual: Double; var since = Date() }
    private var rides: [String: Ride] = [:]

    func carries(_ packID: String) -> Bool { rides[packID]?.task != nil }

    /// Must follow a tap. False means MicroDoc has to stay open.
    func start(_ packID: String, title: String, usual: Double, lost: @escaping @MainActor () -> Void) -> Bool {
        guard #available(iOS 26, *) else { return false }
        let name = "\(Bundle.main.bundleIdentifier ?? "").ask.\(UUID().uuidString.prefix(8))"
        rides[packID] = Ride(title: title, words: "Starting", usual: max(usual, 30))
        BGTaskScheduler.shared.register(forTaskWithIdentifier: name, using: .main) { task in
            MainActor.assumeIsolated {
                guard let t = task as? BGContinuedProcessingTask, self.rides[packID] != nil else { task.setTaskCompleted(success: false); return }
                t.progress.totalUnitCount = 1000
                t.expirationHandler = { Task { @MainActor in
                    DirectAsk.shared.note("iOS or the lock screen ended the job")
                    if self.rides.removeValue(forKey: packID) != nil { t.setTaskCompleted(success: false); lost() }
                } }
                self.rides[packID]?.task = t
                DirectAsk.shared.note("iOS is keeping MicroDoc running")
                self.tell(packID, nil)
            }
        }
        let r = BGContinuedProcessingTaskRequest(identifier: name, title: title, subtitle: "Starting")
        r.strategy = .fail
        do { try BGTaskScheduler.shared.submit(r); return true }
        catch { DirectAsk.shared.note("iOS won't keep MicroDoc running: \(error)"); rides[packID] = nil; return false }
    }

    /// Called only when something has really come back. The bar goes by the usual time and
    /// slows down as it nears the end, since nobody knows how long is left.
    func tell(_ packID: String, _ words: String?) {
        guard #available(iOS 26, *), var ride = rides[packID] else { return }
        if let words, words != ride.words { ride.words = words; rides[packID] = ride; (ride.task as? BGContinuedProcessingTask)?.updateTitle(ride.title, subtitle: words) }
        guard let t = ride.task as? BGContinuedProcessingTask else { return }
        let part = 1 - exp(-1.6 * Date().timeIntervalSince(ride.since) / ride.usual)
        t.progress.completedUnitCount = max(t.progress.completedUnitCount + 1, Int64(950 * part))
    }

    func finish(_ packID: String, well: Bool) {
        guard #available(iOS 26, *), let t = rides.removeValue(forKey: packID)?.task as? BGContinuedProcessingTask else { return }
        if well { t.progress.completedUnitCount = t.progress.totalUnitCount }
        t.setTaskCompleted(success: well)
    }
}

/// Sends the cards and reads the answer as it comes, piece by piece. `Carrier` keeps
/// MicroDoc running meanwhile.
final class DirectAsk: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = DirectAsk()

    /// Told on the main thread: where it has got to, and that it is still talking; and once, when it is over.
    var onProgress: (@MainActor (_ packID: String, _ now: AskWatch) -> Void)?
    var onEnd: (@MainActor (_ packID: String, _ reply: AskReply) -> Void)?

    private var watches: [String: AskWatch] = [:], tails: [String: Data] = [:], times: [String: Double] = [:], told: [String: Date] = [:]      // on the session's own queue
    /// Instruments for testing: when pieces of the answer arrived.
    @MainActor private(set) var log: [String] = []

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 300                 // the longest silence measured was 12 s
        c.timeoutIntervalForResource = 3600
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    static func file(_ packID: String, _ kind: String) -> URL {
        let dir = PackStore.root.appendingPathComponent("direct", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(packID).\(kind)")
    }

    /// The packs being asked about.
    func waiting() async -> Set<String> { Set(await session.allTasks.filter { $0.state == .running || $0.state == .suspended }.compactMap { Self.about($0)?.id }) }

    /// The settings each check was tested with on 2026-12-27.
    static func body(_ ai: AI, model: String, question: String, cards: Int, writing: Bool = false) -> [String: Any] {
        let ask: [[String: Any]] = [["role": "user", "content": question]]
        switch ai {
        case .claude:
            let most = writing ? max(40, cards * 8) : max(25, cards * 5 / 2)
            // Sonnet 5, Haiku and the 4s may not take the "fallbacks" setting.
            let old = ["claude-opus-4", "claude-sonnet-4", "claude-haiku"].contains { model.hasPrefix($0) } || model == "claude-sonnet-5"
            return ["model": model, "max_tokens": writing && !old ? 128_000 : 64_000, "stream": true, "output_config": ["effort": "medium"], "fallbacks": old ? nil : "default" as Any?,
                    "cache_control": ["type": "ephemeral"], "messages": ask,
                    "tools": [["type": "web_search_20260318", "name": "web_search", "max_uses": most],
                              ["type": "web_fetch_20260318", "name": "web_fetch", "max_uses": most, "max_content_tokens": 8000]]].compactMapValues { $0 }
        }
    }

    func ask(_ ai: AI, _ body: [String: Any], about packID: String, secret: String) throws {
        for kind in ["tally", "answer"] { try? FileManager.default.removeItem(at: Self.file(packID, kind)) }
        try send(ai, body, about: packID, secret: secret)
        note("asked \(ai.rawValue), \(body["model"] ?? "")")
    }

    private func send(_ ai: AI, _ body: [String: Any], about packID: String, secret: String) throws {
        let up = Self.file(packID, "question")
        try JSONSerialization.data(withJSONObject: body).write(to: up, options: .atomic)
        try? FileManager.default.removeItem(at: Self.file(packID, "events"))
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        switch ai {
        case .claude:
            r.setValue(secret, forHTTPHeaderField: "x-api-key")
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            r.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        let t = session.uploadTask(with: r, fromFile: up)
        t.taskDescription = "\(ai.rawValue):\(packID)"
        t.resume()
    }

    private static func about(_ t: URLSessionTask) -> (ai: AI, id: String)? {
        guard let p = t.taskDescription?.split(separator: ":", maxSplits: 1), p.count == 2, let ai = AI(rawValue: String(p[0])) else { return nil }
        return (ai, String(p[1]))
    }

    /// Claude's stretches so far: what they said and used. On disk, because MicroDoc may be
    /// closed between two of them.
    private struct Tally: Codable { var text = "", seconds = 0.0, dollars = 0.0, rounds = 0 }

    /// Take in one stretch; send it back if it only paused. Nil while there's more to come.
    private func claude(_ id: String, _ stream: Data, status: Int, took: Double) -> AskReply? {
        var r = AskReply()
        let f = Self.file(id, "tally")
        var sum = (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode(Tally.self, from: $0) } ?? Tally()
        if status != 200, status != 0 { r.error = AskReply.problem(String(decoding: stream, as: UTF8.self), status, .claude); return r }
        let s = ClaudeStretch(stream)
        ClaudeSpent.add(s.dollars, unpriced: s.stop == nil || s.dollars == 0)
        sum.text += s.text; sum.seconds += took; sum.dollars += s.dollars; sum.rounds += 1
        try? JSONEncoder().encode(sum).write(to: f, options: .atomic)
        note("Claude: \(s.stop ?? "no end"), about $\(String(format: "%.2f", sum.dollars)) so far, stretch \(sum.rounds)")
        r.seconds = sum.seconds; r.dollars = sum.dollars
        switch s.stop {
        case "end_turn", "stop_sequence": r.text = sum.text
        case "pause_turn" where sum.rounds < 6:
            guard let q = try? Data(contentsOf: Self.file(id, "question")), var body = try? JSONSerialization.jsonObject(with: q) as? [String: Any],
                  let key = ClaudeAccount.key else { r.error = .cutOff; return r }
            body["messages"] = (body["messages"] as? [Any] ?? []) + [["role": "assistant", "content": s.blocks] as [String: Any]]
            if let c = s.container { body["container"] = c }
            do { try send(.claude, body, about: id, secret: key); return nil } catch { r.error = .cutOff }
        case "refusal": r.error = .other("Claude declined to check these cards. You can ask a different AI.")
        default: r.error = s.fault.map { AskReply.problem($0, 0, .claude) } ?? .cutOff
        }
        return r
    }

    func stop(_ packID: String) async { for t in await session.allTasks where Self.about(t)?.id == packID { t.cancel() } }

    func note(_ s: String) {
        let line = "\(Date().formatted(.iso8601)) \(s)"
        Task { @MainActor in log.append(line); if log.count > 400 { log.removeFirst(100) } }
    }
    // MARK: The session's own calls

    /// iOS's own clock for the whole exchange.
    func urlSession(_ s: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        if let id = Self.about(task)?.id { times[id] = metrics.taskInterval.duration }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let id = Self.about(dataTask)?.id else { return }
        let f = Self.file(id, "events")
        var now = watches[id] ?? AskWatch()
        let before = watches[id]
        if let h = try? FileHandle(forWritingTo: f) { _ = try? h.seekToEnd(); try? h.write(contentsOf: data); try? h.close() }
        else { try? data.write(to: f) }
        // Read whole lines only; the rest waits for the next piece.
        var have = (tails[id] ?? Data()) + data
        if let end = have.lastIndex(of: 10) {
            for l in have[...end].split(separator: 10) { now.take(Data(l)) }
            have = Data(have[have.index(after: end)...])
        }
        tails[id] = have; watches[id] = now
        guard now != before
                || Date().timeIntervalSince(told[id] ?? .distantPast) > 5 else { return }
        told[id] = .now
        if now != before { note("\(now.step), \(now.searches) searches\(now.query == before?.query ? "" : ", terms \(now.query?.count ?? 0) letters")") }
        Task { @MainActor in self.onProgress?(id, now) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didSendBodyData n: Int64, totalBytesSent: Int64, totalBytesExpectedToSend all: Int64) {
        guard totalBytesSent >= all, let id = Self.about(task)?.id else { return }
        var now = watches[id] ?? AskWatch()
        guard now.step == .sending else { return }
        now.step = .reading; watches[id] = now
        Task { @MainActor in self.onProgress?(id, now) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let (ai, id) = Self.about(task) else { return }
        let took = times.removeValue(forKey: id) ?? 0
        tails[id] = nil
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        let stream = (try? Data(contentsOf: Self.file(id, "events"))) ?? Data()
        var reply: AskReply
        if let e = error as? URLError {
            reply = AskReply(); reply.error = e.code == .cancelled ? .canceled : stream.isEmpty ? .offline : .cutOff
            if ai == .claude, !stream.isEmpty { ClaudeSpent.add(0, unpriced: true) }
        } else {
            switch ai {
            case .claude:
                guard let r = claude(id, stream, status: status, took: took) else { return }  // it paused, and has been sent on
                reply = r
            }
        }
        if reply.text == nil { reply.partial = Self.partial(id, ai); reply.pages = Self.pages(id) }
        reply.ai = ai; reply.searches = watches.removeValue(forKey: id)?.searches ?? 0
        note("over: \(status), \(stream.count) bytes, \(reply.searches) searches, \(reply.text?.count ?? -1) characters\(error.map { ", \($0.localizedDescription)" } ?? "")")
        // The answer is on disk before anything is done with it.
        if let t = reply.text { try? Data(t.utf8).write(to: Self.file(id, "answer"), options: .atomic) }
        for kind in ["events", "question", "tally"] { try? FileManager.default.removeItem(at: Self.file(id, kind)) }
        let done = reply
        Task { @MainActor in self.onEnd?(id, done) }
    }

    // MARK: Answers waiting to be used

    /// The words of an unfinished answer, from what had come back. For a pack being written:
    /// its finished cards are worth keeping. A half-finished check is never used.
    static func partial(_ packID: String, _ ai: AI) -> String {
        let stream = (try? Data(contentsOf: file(packID, "events"))) ?? Data()
        switch ai {
        case .claude:
            let before = (try? Data(contentsOf: file(packID, "tally"))).flatMap { try? JSONDecoder().decode(Tally.self, from: $0) }?.text ?? ""
            let now = ClaudeStretch(stream).text
            return before.hasSuffix(now) ? before : before + now
        }
    }

    /// The pages an AI had really opened before it was broken off, "title: address", each once.
    static func pages(_ packID: String) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for line in String(decoding: (try? Data(contentsOf: file(packID, "events"))) ?? Data(), as: UTF8.self).split(separator: "\n")
            where line.hasPrefix("data: ") && (line.contains("web_fetch_result") || line.contains("open_page")) {
            guard let e = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8)) as? [String: Any] else { continue }
            let c = (e["content_block"] as? [String: Any])?["content"] as? [String: Any]                   // Claude
            let a = (e["item"] as? [String: Any])?["action"] as? [String: Any]                             // OpenAI
            let url = c?["type"] as? String == "web_fetch_result" ? c?["url"] as? String : a?["type"] as? String == "open_page" ? a?["url"] as? String : nil
            guard let url, url.hasPrefix("https://"), seen.insert(url).inserted else { continue }
            let title = (c?["content"] as? [String: Any])?["title"] as? String
            out.append(title.map { "\($0.prefix(90)): \(url)" } ?? url)
        }
        return out
    }

    static func savedAnswer(_ packID: String) -> String? { try? String(contentsOf: file(packID, "answer"), encoding: .utf8) }
    /// Used: it moves beside the pack's record, word for word, for whoever checks later.
    static func fileAway(_ packID: String, record: String) {
        let dir = PackRecord.folder(record)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "answer-\(Int(Date().timeIntervalSince1970)).txt"
        try? FileManager.default.moveItem(at: file(packID, "answer"), to: dir.appendingPathComponent(name))
    }
}

// ==== LEGO END: 32 The Direct Ask (A Long Question That Survives a Locked Phone) ====



// ==== LEGO START: 33 Asking From the App (Ask, Wait, Take the Answer) ====

/// How far a question has got. The stage itself is kept with the pack.
struct Asking {
    var now = AskWatch()
    var heard = Date()           // when anything last came back
    var carried = false          // it goes on if you leave MicroDoc or lock the phone
    var landing = false          // the answer is here; its pages are being opened
    var from: String?
    var done = 0, of = 0
}

/// How long an AI really takes per card on this phone, and what it costs: the middle of the
/// last eight times (Thomas's ModelTimings: the middle, so one odd run doesn't pull the
/// number). Until it has been asked here, the one measured run of each (AI.tested) stands in.
enum AskTimes {
    enum What: String { case seconds = "askSecondsPerCard", dollars = "askDollarsPerCard" }
    private static func all(_ w: What) -> [String: [Double]] { UserDefaults.standard.dictionary(forKey: w.rawValue) as? [String: [Double]] ?? [:] }

    /// Writing takes longer than checking, so it is timed apart.
    static let writing = " writing"

    static func record(_ w: What, _ total: Double, cards: Int, _ ai: AI, _ model: String?) {
        guard total > 0, cards > 0 else { return }
        var a = all(w)
        let who = model ?? ai.rawValue
        a[who] = Array(((a[who] ?? []) + [total / Double(cards)]).suffix(8))
        UserDefaults.standard.set(a, forKey: w.rawValue)
    }
    /// For the model that would answer now. One never used here borrows the time of the
    /// measured one, but not its cost: zero means not known yet.
    @MainActor static func perCard(_ w: What, _ ai: AI, writing: Bool = false) -> Double {
        let now = ModelChoice.shared.model(ai).id, measured = now == ai.tested.id
        let t = (all(w)[now + (writing ? Self.writing : "")] ?? (writing ? nil : measured ? all(w)[ai.rawValue] : nil) ?? []).sorted(), n = t.count
        guard n > 0 else { return writing || (w == .dollars && !measured) ? 0 : w == .seconds ? ai.tested.seconds : ai.tested.dollars }
        return n % 2 == 1 ? t[n / 2] : (t[n / 2 - 1] + t[n / 2]) / 2
    }
    /// "about eight minutes"
    @MainActor static func time(cards: Int, _ ai: AI, writing: Bool = false) -> String {
        let m = max(1, Int((perCard(.seconds, ai, writing: writing) * Double(cards) / 60).rounded()))
        let small = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return "about \(m <= 10 ? small[m - 1] : "\(Int((Double(m) / 5).rounded()) * 5)") \(m == 1 ? "minute" : "minutes")"
    }
    /// "about $2"
    @MainActor static func cost(cards: Int, _ ai: AI, writing: Bool = false) -> String {
        let d = perCard(.dollars, ai, writing: writing) * Double(cards)
        return d == 0 ? "an amount MicroDoc doesn\u{2019}t know yet" : d < 0.75 ? "less than a dollar" : "about $\(Int(d.rounded()))"
    }
}

/// What MicroDoc's own questions to Claude have cost, month by month (owner, 2026-12-28). Not the
/// account's bill: an ordinary key can't ask for that. A job that was broken off never says what
/// it cost, so then the sum is a "least".
enum ClaudeSpent {
    private static let store = "claudeSpent", open = "claudeUnpriced"
    static func month(_ d: Date = .now) -> String { let c = Calendar.current.dateComponents([.year, .month], from: d); return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0) }
    private static func all(_ k: String) -> [String: Double] { UserDefaults.standard.dictionary(forKey: k) as? [String: Double] ?? [:] }
    static func add(_ dollars: Double, unpriced: Bool = false, month m: String = month()) {
        for (k, v) in [(store, dollars), (open, unpriced ? 1 : 0)] where v > 0 { var a = all(k); a[m, default: 0] += v; UserDefaults.standard.set(a, forKey: k) }
    }
    /// "About $8 with Claude this month."
    static var words: String? {
        let d = all(store)[month()] ?? 0, unknown = (all(open)[month()] ?? 0) > 0
        guard d > 0 || unknown else { return nil }
        if d == 0 { return "This month\u{2019}s jobs were stopped, and those don\u{2019}t say what they cost." }
        if unknown { return "At least $\(String(format: "%.2f", d)) with Claude this month. A job that is stopped doesn\u{2019}t say what it cost." }
        return "About $\(String(format: "%.2f", d)) with Claude this month."
    }
}

extension AppModel {
    func listenForAnswers() {
        DirectAsk.shared.onProgress = { [weak self] id, n in
            guard let self, asking[id] != nil else { return }      // stopped meanwhile
            if n.pieces != asking[id]?.now.pieces { asking[id]?.heard = .now }
            asking[id]?.now = n
            let writing = making.first { $0.packID == id }?.stage == .writing
            Carrier.shared.tell(id, writing ? n.writingWords : n.words)
        }
        DirectAsk.shared.onEnd = { [weak self] id, reply in
            guard let self else { return }
            if reply.text != nil, let m = making.first(where: { $0.packID == id }) {
                let writing = m.stage == .writing, who = (m.askedModel?.id ?? reply.ai.rawValue) + (writing ? AskTimes.writing : "")
                let n = writing ? min(Draft.round, Draft(id).missing(from: m.firstID ?? 0, count: m.count).count) : m.count
                AskTimes.record(.seconds, reply.seconds, cards: n, reply.ai, who)
                AskTimes.record(.dollars, reply.dollars, cards: n, reply.ai, who)
            }
            if let p = reply.partial { keepCards(p, pages: reply.pages, id) }
            if reply.text == nil { stopWaiting(id, reply.error == .canceled ? nil : reply.error) }
            else { Task { await self.takeSavedAnswer(id) } }
        }
    }

    /// Signs in first if need be, then sends the cards. Returns true after a first sign-in.
    @discardableResult
    func ask(_ ai: AI, about packID: String) async -> Bool {
        let first = false
        do {
            guard var m = making.first(where: { $0.packID == packID }), m.stage != .asking, busy(besides: packID) == nil, let have = installedPack(packID) else { return first }
            m.stage = .asking; m.trouble = nil; m.asked = ai; m.askedAt = .now
            LastChoice.checker.value = ai.rawValue
            updateMaking(m)
            asking[packID] = Asking()
            asking[packID]?.carried = Carrier.shared.start(packID, title: "\(ai.rawValue) is checking \(m.topic)", usual: AskTimes.perCard(.seconds, ai) * Double(m.count)) { [weak self] in
                Task { await DirectAsk.shared.stop(packID) }
                self?.stopWaiting(packID, .cutOff)
            }
            let secret = try await ai.secret()
            try await ModelChoice.shared.refresh(ai)
            let model = ModelChoice.shared.model(ai)
            if var m = making.first(where: { $0.packID == packID }) { m.askedModel = model; updateMaking(m) }
            guard making.first(where: { $0.packID == packID })?.stage == .asking else { return first }      // stopped meanwhile
            let question = CommissionPrompt.secondOpinion(title: m.topic, packID: have.pack.packID, cards: have.cards, quotes: m.quotes)
            try DirectAsk.shared.ask(ai, DirectAsk.body(ai, model: model.id, question: question, cards: have.cards.count), about: packID, secret: secret)
        } catch { stopWaiting(packID, Self.plain(error)) }
        return first
    }

    static func plain(_ error: Error) -> DirectError? {
        if let d = error as? DirectError { return d == .canceled ? nil : d }
        return error is URLError ? .offline : .other(error.localizedDescription)
    }

    /// Back to the second-opinion page, with the reason if there is one. Nothing else changes.
    func stopWaiting(_ packID: String, _ why: DirectError?) {
        Carrier.shared.finish(packID, well: false)
        asking[packID] = nil
        guard var m = making.first(where: { $0.packID == packID }) else { return }
        if m.stage == .asking { m.stage = .secondOpinion }
        if m.stage == .writing { m.stage = .beingWritten }
        m.trouble = why
        updateMaking(m)
    }

    func stopAsking(_ packID: String) async {
        stopWaiting(packID, nil)
        await DirectAsk.shared.stop(packID)
    }

    /// Whenever MicroDoc comes to the front: use an answer still waiting, and notice
    /// a question that was lost.
    func resumeAsking() async {
        let open = making.filter { $0.stage == .asking || $0.stage == .writing }.map(\.packID)
        guard !open.isEmpty else { return }
        for id in open where DirectAsk.savedAnswer(id) != nil { await takeSavedAnswer(id) }
        // MicroDoc was closed altogether during a check: that check is gone.
        for id in open where asking[id] == nil {
            guard var m = making.first(where: { $0.packID == id }), m.stage == .asking || m.stage == .writing else { continue }
            if m.stage == .writing, installedPack(id) != nil { m.stage = .lookingUp; updateMaking(m) } else {
                if let ai = m.asked { keepCards(DirectAsk.partial(id, ai), pages: DirectAsk.pages(id), id); try? FileManager.default.removeItem(at: DirectAsk.file(id, "events")) }
                stopWaiting(id, .cutOff)
            }
        }
    }

    /// Only while MicroDoc is running: a page that couldn't be opened because iOS had paused
    /// the app would let a correction in unproven.
    func takeSavedAnswer(_ packID: String) async {
        if making.first(where: { $0.packID == packID })?.stage == .writing { return await takeCards(packID) }
        guard UIApplication.shared.applicationState != .background || Carrier.shared.carries(packID), asking[packID]?.landing != true,
              making.first(where: { $0.packID == packID })?.stage == .asking,
              let reply = DirectAsk.savedAnswer(packID), let have = installedPack(packID) else { return }
        asking[packID, default: Asking()].landing = true
        Carrier.shared.tell(packID, "Opening the pages it points to")
        Announce.say("\(making.first { $0.packID == packID }?.asked?.rawValue ?? "The AI") has answered")
        let time = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(time) }
        do {
            _ = try await takeAnswer(reply, for: packID, arrived: { asking[packID]?.from = $0.checked_by },
                                     progress: { done, of in Task { @MainActor in self.asking[packID]?.done = done; self.asking[packID]?.of = of; Carrier.shared.tell(packID, nil) } })
            asking[packID] = nil
            Carrier.shared.finish(packID, well: true)
            Announce.say("Ready to read")
        } catch { stopWaiting(packID, .other(error.localizedDescription)) }
        DirectAsk.fileAway(packID, record: have.pack.packID)
    }

    // MARK: Corrected cards

    /// Put the corrected cards in without moving anything you are looking at. The card on
    /// screen stays as it is until you leave it. One you had read comes back as unread, a
    /// few subjects on, and says Updated that once (owner, 2026-12-27).
    func land(_ changed: Set<String>) {
        let new = Dictionary(PackStore.loadCards().filter { changed.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let open = currentItem.flatMap { $0.isRecall ? nil : $0.card.id }.flatMap { new[$0] != nil ? $0 : nil }
        replace(new, except: open == nil ? nil : page)
        if let open { held[open] = new[open] }
        for id in new.keys where id != open && reading.read[id] != nil { returnUpdated(id) }
        reading.save()
        bringBackUpdated()
    }

    /// Called as you leave a subject.
    func letGo(_ id: String) {
        guard let card = held.removeValue(forKey: id) else { return }
        replace([id: card], except: nil)
        if reading.read[id] != nil { returnUpdated(id); bringBackUpdated() }
    }

    private func returnUpdated(_ id: String) {
        reading.markUnread(id)
        reading.updated = (reading.updated ?? []).union([id])
    }

    /// Updated cards are dealt again, spaced out, soon after the one you're on.
    func bringBackUpdated() {
        guard let updated = reading.updated, !updated.isEmpty else { return }
        let soon = Set(deck.dropFirst(page).prefix(4 * updated.count + 4).filter { !$0.isRecall }.map(\.card.id))
        dealAhead(cards.filter { updated.contains($0.id) && !soon.contains($0.id) && held[$0.id] == nil }, every: 4)
    }
}

// ==== LEGO END: 33 Asking From the App (Ask, Wait, Take the Answer) ====
