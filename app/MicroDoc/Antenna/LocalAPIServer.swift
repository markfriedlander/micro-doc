//  LocalAPIServer.swift — The Antenna. Lets Claude Code drive MicroDoc over WiFi,
//  doing anything a human can do in the app, and inspect anything the app shows.
//
//  Lineage: the Keychain / NWListener / HTTP-parsing machinery is Posey's, by way of
//  Thomas (AI Camera), retyped. Port 8768 (family: Posey 8765, Hal 8766, Thomas 8767).
//
//  Settled philosophy (from the studio): instrument everything; never infer what can
//  be seen or measured; WiFi only, never USB; DEBUG builds only.
//
//  Routes (all require  Authorization: Bearer <token>):
//    GET  /state                       current page, card, appearance, overflow, counts
//    GET  /cards                       every card: id, headline, category, read
//    GET  /reading                     the full reading state (read marks, last card)
//    GET  /layout                      pages whose footer was pushed off (should be none), text size, scheme
//    GET  /screenshot                  PNG of the key window (base64)
//    POST /next  /prev                 swipe up / down (next / previous subject)
//    POST /right /left                 swipe sideways within a subject (deeper / back out)
//    GET  /pages                       the current subject's pages as laid out now (kind, label, text)
//    POST /goto?id=MD0003              jump to a card
//    POST /open?target=source|experience   tap Source / Listen-Watch
//    POST /close                       close the source browser
//    POST /appearance?mode=system|light|dark
//    POST /dynamictype?size=system|large|xxxLarge|accessibility1…accessibility5
//    POST /markread?id=MD0003          mark read now (as if dwelled)
//    POST /image?show=1|0              tap the image (full-screen viewer) / Done
//    POST /reading/reset               clear all read marks (testing)
//    POST /reshuffle                   re-deal the varied reading order (testing)
//    POST /browse?to=canon | ?category=Art | ?era=1900   open My Canon / a browse list
//    POST /browse?close=1              close the browse sheet
//    POST /jump?id=MD0003              tap a card in a browse list (records BACK)
//    POST /back                        tap BACK
//    GET  /canon                       My Canon numbers as shown
//    GET  /packs                       installed packs (the ledger)
//    POST /import?file=Documents/x.microdoc   open a pack (shows the preview)
//    POST /import/confirm?revisions=0|1       tap Add to library
//    POST /import/cancel                      tap Cancel
//    GET  /commission?topic=space&count=10    the prompt Copy would put on the clipboard
//    POST /pictures?mode=photos|drawings       the Pictures setting
//    POST /sources?reader=0|1&dark=0|1         the Sources settings (Reader view, match dark mode)
//    GET  /recall                              subjects due to come back, and this session's count
//    POST /recall?id=MD0003                    slip a returning subject in right after this one (testing)
//    POST /recall/reveal                       tap the veil on the current returning subject
//    GET  /guide                              the Guide text bundled in this build (sha256 + markdown)
//    POST /mark?read=0|1&ids=MD1,MD2 | &category=Art | &era=1900 | &pack=<uuid@v> | &all=1

import Foundation
import Network
import Security
import UIKit
import SwiftUI

#if DEBUG

// ==== LEGO START: 11 The Antenna (Class, Token, Address) ====

@MainActor
final class LocalAPIServer {

    static let shared = LocalAPIServer()
    static let port: UInt16 = 8768

    weak var model: AppModel?
    private var listener: NWListener?
    var isRunning: Bool { listener != nil }

    private static let keychainService = "com.MarkFriedlander.MicroDoc"
    private static let keychainAccount = "localAPIToken"

    static func loadOrCreateToken() -> String {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: keychainService as CFString,
            kSecAttrAccount: keychainAccount as CFString,
            kSecReturnData: true
        ]
        var item: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data, let token = String(data: data, encoding: .utf8) { return token }
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let add: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: keychainService as CFString,
            kSecAttrAccount: keychainAccount as CFString,
            kSecValueData: Data(token.utf8) as CFData
        ]
        SecItemAdd(add as CFDictionary, nil)
        return token
    }

    /// Cached for the process lifetime (Posey's scar: a computed token that re-generated
    /// on each access made every request 401 where the keychain rejected the write).
    static let apiToken: String = loadOrCreateToken()

    static func localIPAddress() -> String {
        var best = "127.0.0.1"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return best }
        defer { freeifaddrs(ifaddr) }
        var ptr = ifaddr
        while let iface = ptr?.pointee {
            defer { ptr = ptr?.pointee.ifa_next }
            guard iface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            guard String(cString: iface.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(iface.ifa_addr, socklen_t(iface.ifa_addr.pointee.sa_len),
                        &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            if !ip.isEmpty && ip != "0.0.0.0" { best = ip }
        }
        return best
    }

    var connectionInfo: String { "http://\(Self.localIPAddress()):\(Self.port)  token: \(Self.apiToken)" }

    func start() {
        guard !isRunning else { return }
        do {
            let ip = Self.localIPAddress(), port = Self.port, token = Self.apiToken
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            l.newConnectionHandler = { [weak self] conn in
                conn.start(queue: .global(qos: .userInitiated))
                Task { await self?.handleConnection(conn) }
            }
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    NSLog("MicroDocAPI: Ready — %@:%d", ip, Int(port))
                    NSLog("MicroDocAPI: Token — %@", token)
                    // Drop address + token at a known path in the app's tmp/ so a host
                    // harness can read it without the (redacting) unified log.
                    try? "\(ip)\n\(port)\n\(token)\n".write(
                        toFile: NSTemporaryDirectory() + "microdoc-api-token.txt",
                        atomically: true, encoding: .utf8)
                case .failed(let e):
                    NSLog("MicroDocAPI: Failed — %@", "\(e)")
                default: break
                }
            }
            l.start(queue: .global(qos: .userInitiated))
            listener = l
        } catch {
            NSLog("MicroDocAPI: Could not start NWListener — %@", "\(error)")
        }
    }

    func stop() { listener?.cancel(); listener = nil }
}

// ==== LEGO END: 11 The Antenna (Class, Token, Address) ====

// ==== LEGO START: 12 HTTP Plumbing (Parse, Respond) ====

extension LocalAPIServer {

    fileprivate struct ParsedRequest {
        let method: String
        let path: String
        let query: [String: String]
        let token: String?
        let bodyData: Data?
    }

    private func handleConnection(_ conn: NWConnection) async {
        guard let data = await receiveRequest(conn), let req = parseRequest(data) else {
            respond(conn, status: 400, body: #"{"error":"Bad request"}"#); return
        }
        guard req.token == Self.apiToken else {
            respond(conn, status: 401, body: #"{"error":"Unauthorized"}"#); return
        }
        let (status, body) = route(req)
        respond(conn, status: status, body: body)
    }

    private func receiveRequest(_ conn: NWConnection) async -> Data? {
        await withCheckedContinuation { cont in
            var buf = Data()
            let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])
            var resumed = false
            func finish(_ v: Data?) { guard !resumed else { return }; resumed = true; cont.resume(returning: v) }
            func next() {
                conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { chunk, _, done, err in
                    if let chunk { buf.append(chunk) }
                    if let r = buf.range(of: sep) {
                        let head = String(data: Data(buf[..<r.lowerBound]), encoding: .utf8) ?? ""
                        if let cl = head.components(separatedBy: "\r\n")
                            .first(where: { $0.lowercased().hasPrefix("content-length:") })
                            .flatMap({ Int($0.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") }) {
                            if buf.count - r.upperBound >= cl { finish(buf); return }
                        } else { finish(buf); return }
                    }
                    if done || err != nil { finish(buf.isEmpty ? nil : buf) } else { next() }
                }
            }
            next()
        }
    }

    fileprivate func parseRequest(_ data: Data) -> ParsedRequest? {
        let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])
        guard let r = data.range(of: sep),
              let head = String(data: Data(data[..<r.lowerBound]), encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let rp = (lines.first ?? "").components(separatedBy: " ")
        guard rp.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let i = line.firstIndex(of: ":") {
                headers[line[..<i].lowercased().trimmingCharacters(in: .whitespaces)] =
                    line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let token = headers["authorization"].flatMap { $0.lowercased().hasPrefix("bearer ") ? String($0.dropFirst(7)) : nil }
        let comps = URLComponents(string: rp[1])
        var query: [String: String] = [:]
        comps?.queryItems?.forEach { query[$0.name] = $0.value ?? "" }
        let body = data[r.upperBound...]
        return ParsedRequest(method: rp[0], path: comps?.path ?? rp[1], query: query,
                             token: token, bodyData: body.isEmpty ? nil : Data(body))
    }

    private func respond(_ conn: NWConnection, status: Int, body: String) {
        let reason = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 404: "Not Found",
                      409: "Conflict", 500: "Internal Server Error"][status] ?? "OK"
        let bodyData = Data(body.utf8)
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bodyData, completion: .contentProcessed { _ in conn.cancel() })
    }

    fileprivate func json(_ obj: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return "{}" }
        return String(data: d, encoding: .utf8) ?? "{}"
    }
}

// ==== LEGO END: 12 HTTP Plumbing (Parse, Respond) ====

// ==== LEGO START: 13 Routes (Dispatch, Handlers, Screenshot) ====

extension LocalAPIServer {

    fileprivate func route(_ req: ParsedRequest) -> (Int, String) {
        guard let m = model else { return (500, #"{"error":"model not attached"}"#) }
        switch (req.method, req.path) {
        case ("GET", "/state"):      return (200, json(state(m)))
        case ("GET", "/cards"):
            return (200, json(m.cards.enumerated().map { i, c in
                ["index": i, "id": c.id, "headline": c.headline, "category": c.category,
                 "kind": c.kind, "read": m.reading.read[c.id] != nil, "image": c.image.status] as [String: Any]
            }))
        case ("GET", "/reading"):
            let data = (try? JSONEncoder.iso.encode(m.reading)) ?? Data()
            return (200, String(data: data, encoding: .utf8) ?? "{}")
        case ("GET", "/layout"):
            return (200, json([
                "pageOverflow": m.pageOverflow,
                "dynamicType": m.dynamicTypeOverride.map { "\($0)" } ?? "system",
                "colorScheme": m.effectiveColorScheme == .dark ? "dark" : "light",
                "screen": screenInfo()
            ]))
        case ("GET", "/screenshot"): return screenshot()
        case ("POST", "/right"):     m.right(); return (200, json(state(m)))
        case ("POST", "/left"):      m.left(); return (200, json(state(m)))
        case ("GET", "/pages"):
            guard let c = m.currentCard else { return (409, #"{"error":"at the end page"}"#) }
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let win = scene?.windows.first { $0.isKeyWindow }
            let ins = win?.safeAreaInsets ?? .zero
            let b = win?.bounds.size ?? .zero
            let ts = m.dynamicTypeOverride ?? DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large
            let metrics = PageMetrics(size: CGSize(width: b.width, height: b.height - ins.top - ins.bottom),
                                      typeSize: ts, bold: UIAccessibility.isBoldTextEnabled)
            let pages = Paginator.pages(for: c, metrics: metrics)
            return (200, json(["id": c.id, "count": pages.count, "current": m.currentSubPage,
                               "pages": pages.map { pg in
                                   ["index": pg.index, "kind": "\(pg.kind)", "label": pg.label ?? NSNull(),
                                    "picture": pg.picture?.file ?? NSNull(), "text": pg.text,
                                    "closing": pg.closing ?? NSNull()] as [String: Any] }]))
        case ("POST", "/next"):      m.next(); return (200, json(state(m)))
        case ("POST", "/prev"):      m.previous(); return (200, json(state(m)))
        case ("POST", "/goto"):
            guard let id = req.query["id"], m.go(to: id) else { return (404, #"{"error":"unknown card id"}"#) }
            return (200, json(state(m)))
        case ("POST", "/open"):
            switch req.query["target"] {
            case "source":
                return m.openSource() ? (200, json(state(m))) : (409, #"{"error":"card has no source"}"#)
            case "experience":
                guard let s = m.currentCard?.primaryExperience?.url, let url = URL(string: s) else {
                    return (409, #"{"error":"card has no experience link"}"#)
                }
                UIApplication.shared.open(url)
                return (200, json(["opened": s]))
            default: return (400, #"{"error":"target must be source or experience"}"#)
            }
        case ("POST", "/close"):     m.closeBrowser(); return (200, json(state(m)))
        case ("POST", "/appearance"):
            guard let a = req.query["mode"].flatMap(AppearanceChoice.init) else {
                return (400, #"{"error":"mode must be system, light or dark"}"#)
            }
            m.appearance = a; return (200, json(state(m)))
        case ("POST", "/dynamictype"):
            let sizes: [String: DynamicTypeSize] = [
                "xSmall": .xSmall, "small": .small, "medium": .medium, "large": .large, "xLarge": .xLarge,
                "xxLarge": .xxLarge, "xxxLarge": .xxxLarge, "accessibility1": .accessibility1,
                "accessibility2": .accessibility2, "accessibility3": .accessibility3,
                "accessibility4": .accessibility4, "accessibility5": .accessibility5]
            let s = req.query["size"] ?? "system"
            if s == "system" { m.dynamicTypeOverride = nil }
            else if let v = sizes[s] { m.dynamicTypeOverride = v }
            else { return (400, json(["error": "unknown size", "valid": ["system"] + sizes.keys.sorted()])) }
            m.pageOverflow.removeAll()
            return (200, json(state(m)))
        case ("POST", "/image"):
            if req.query["show"] == "0" { m.closeImage(); return (200, json(state(m))) }
            guard let c = m.currentCard, c.image.file != nil || c.drawing != nil else { return (409, #"{"error":"card has no image"}"#) }
            m.enlargedBeat = req.query["beat"].flatMap(Int.init)      // ?beat=N: a story page's own picture
            m.enlargedImageCardID = c.id; return (200, json(state(m)))
        case ("POST", "/reading/reset"): m.resetReading(); return (200, json(state(m)))
        case ("POST", "/browse"):
            if req.query["close"] != nil { m.browse = nil }
            else if let c = req.query["category"] { m.browse = .category(c) }
            else if let e = req.query["era"].flatMap(Int.init) { m.browse = .era(e) }
            else { m.browse = .canon }
            return (200, json(state(m)))
        case ("POST", "/jump"):
            guard let id = req.query["id"], m.cards.contains(where: { $0.id == id }) else { return (404, #"{"error":"unknown card id"}"#) }
            m.jump(to: id); return (200, json(state(m)))
        case ("POST", "/back"): m.back(); return (200, json(state(m)))
        case ("GET", "/canon"):
            let s = m.canonStats
            return (200, json(["cards": s.cards, "cardsRead": s.cardsRead, "subjects": s.subjects,
                               "subjectsExplored": s.subjectsExplored,
                               "categories": s.categories.map { ["name": $0.name, "read": $0.read, "total": $0.total] },
                               "recent": s.recent.map(\.id)]))
        case ("GET", "/packs"):
            let data = (try? JSONEncoder.iso.encode(PackStore.installed())) ?? Data()
            return (200, String(data: data, encoding: .utf8) ?? "[]")
        case ("POST", "/import"):
            guard let rel = req.query["file"], !rel.contains("..") else { return (400, #"{"error":"file= path under the app container"}"#) }
            m.beginImport(URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(rel))
            if let msg = m.importMessage { m.importMessage = nil; return (409, json(["error": msg])) }
            guard let p = m.pendingImport else { return (500, #"{"error":"no preview"}"#) }
            return (200, json(["title": p.manifest.title, "new": p.newCards.count, "identical": p.identical.count,
                               "revisions": p.revisions.count, "conflicts": p.conflicts.count,
                               "alreadyInstalled": p.alreadyInstalled]))
        case ("POST", "/import/confirm"):
            m.confirmImport(applyRevisions: req.query["revisions"] == "1")
            let msg = m.importMessage ?? ""; m.importMessage = nil
            return (200, json(["message": msg, "cardCount": m.cards.count]))
        case ("POST", "/import/cancel"): m.cancelImport(); return (200, json(state(m)))
        case ("GET", "/commission"):
            let topic = req.query["topic"] ?? "space", count = Int(req.query["count"] ?? "10") ?? 10
            return (200, json(["prompt": m.commissionPrompt(topic: topic, count: count)]))
        case ("GET", "/guide"):
            let g = Guide.markdown
            return (200, json(["sha256": Hash.sha256(Data(g.utf8)), "markdown": g]))
        case ("GET", "/recall"):
            return (200, json(["due": m.dueRecalls().map(\.id),
                               "waiting": m.deck.filter(\.isRecall).map(\.card.id),
                               "revealed": Array(m.revealedRecalls).sorted(),
                               "history": (m.reading.recall ?? [:]).mapValues { ["step": $0.step] }]))
        case ("POST", "/recall"):
            guard let id = req.query["id"], let c = m.cards.first(where: { $0.id == id }) else { return (404, #"{"error":"unknown card id"}"#) }
            m.insertRecall(c, at: m.page + 1); return (200, json(state(m)))
        case ("POST", "/recall/reveal"):
            guard let item = m.currentItem, item.isRecall else { return (409, #"{"error":"not on a returning subject"}"#) }
            m.revealRecall(item.card); return (200, json(state(m)))
        case ("POST", "/sources"):
            if let r = req.query["reader"] { m.sourcesInReader = r == "1" }
            if let d = req.query["dark"] { m.sourcesDark = d == "1" }
            return (200, json(state(m)))
        case ("POST", "/pictures"):
            guard let mode = req.query["mode"].flatMap(PictureMode.init) else { return (400, #"{"error":"mode=photos|drawings"}"#) }
            m.pictureMode = mode; return (200, json(["pictures": mode.rawValue, "drawings": m.drawingCount]))
        case ("POST", "/mark"):
            let isRead = req.query["read"] == "1"
            var ids: [String] = []
            if let s = req.query["ids"] { ids = s.split(separator: ",").map(String.init) }
            else if let c = req.query["category"] { ids = m.cards(inCategory: c).map(\.id) }
            else if let e = req.query["era"].flatMap(Int.init) { ids = m.cards(inEra: e).map(\.id) }
            else if let k = req.query["pack"] { ids = m.cards(inPack: k).map(\.id) }
            else if req.query["all"] == "1" { ids = m.cards.map(\.id) }
            m.setRead(ids, isRead)
            return (200, json(["marked": ids.count, "read": isRead, "readCount": m.readCount]))
        case ("POST", "/reshuffle"):     m.reshuffle(); return (200, json(state(m)))
        case ("POST", "/markread"):
            guard let id = req.query["id"], m.cards.contains(where: { $0.id == id }) else {
                return (404, #"{"error":"unknown card id"}"#)
            }
            m.reading.markRead(id); m.reading.save(); return (200, json(state(m)))
        default:
            return (404, json(["error": "no route \(req.method) \(req.path)"]))
        }
    }

    private func state(_ m: AppModel) -> [String: Any] {
        var s: [String: Any] = [
            "app": "MicroDoc", "page": m.page, "pageCount": m.deck.count + 1,
            "atEnd": m.isAtEnd, "cardCount": m.cards.count, "readCount": m.readCount,
            "appearance": m.appearance.rawValue,
            "colorScheme": m.effectiveColorScheme == .dark ? "dark" : "light",
            "dynamicType": m.dynamicTypeOverride.map { "\($0)" } ?? "system",
            "browserOpen": m.browserURL != nil,
            "imageViewerOpen": m.enlargedImageCardID != nil,
            "subPage": m.currentSubPage, "subPageCount": m.currentPageCount,
            "isRecall": m.currentItem?.isRecall ?? false,
            "sourcesInReader": m.sourcesInReader, "sourcesDark": m.sourcesDark,
            "browse": m.browse?.id ?? NSNull(),
            "returnStack": m.returnStack,
            "order": m.cards.prefix(12).map { "\($0.category)" },
            "browserURL": m.browserURL?.absoluteString ?? NSNull()
        ]
        if let c = m.currentCard {
            s["card"] = ["id": c.id, "headline": c.headline, "category": c.category,
                         "format": c.format ?? 1, "turn": c.turn ?? NSNull(),
                         "read": m.reading.read[c.id] != nil,
                         "seen": m.reading.seen?[c.id] != nil,
                         "source": c.sourceURL?.absoluteString ?? NSNull(),
                         "experience": c.primaryExperience?.url ?? NSNull()] as [String: Any]
        }
        return s
    }

    private func screenInfo() -> [String: Any] {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let b = scene?.screen.bounds ?? .zero
        return ["widthPt": b.width, "heightPt": b.height, "scale": scene?.screen.scale ?? 0,
                "systemContentSize": UIApplication.shared.preferredContentSizeCategory.rawValue,
                "boldTextEnabled": UIAccessibility.isBoldTextEnabled,
                "reduceMotion": UIAccessibility.isReduceMotionEnabled]
    }

    /// Same non-deprecated method the studio apps use: drawHierarchy on the key window.
    private func screenshot() -> (Int, String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })
                ?? scenes.first?.windows.first else { return (500, #"{"error":"no key window"}"#) }
        let bounds = window.bounds
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = window.screen.scale
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            window.drawHierarchy(in: bounds, afterScreenUpdates: true)
        }
        guard let png = image.pngData() else { return (500, #"{"error":"encode failed"}"#) }
        return (200, json(["width": Int(bounds.width * format.scale), "height": Int(bounds.height * format.scale),
                           "pngBase64": png.base64EncodedString()]))
    }
}

// ==== LEGO END: 13 Routes (Dispatch, Handlers, Screenshot) ====

#endif
