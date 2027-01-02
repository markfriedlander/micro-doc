//
//  MicroDocAuditTests.swift: Apple's accessibility audit, and a walk of the accessibility tree, on MicroDoc's screens.
//
//  Modelled on Thomas's ThomasAuditTests (AI Camera/ThomasUITests) and Hal 4's HalWalkTests, at Mark's direction
//  (2026-12-17). Owner's rule (2026-11-15), kept: navigation in the test takes the same path a person does, by taps
//  (and swipes) on what is on screen; each step is ONE tap or ONE swipe; a step that changes nothing fails the screen
//  with a reason and a picture; nothing is retried.
//
//  TESTS:
//  - testAuditByTaps (the audit of record). For each screen it STARTS MicroDoc fresh (as a person opens it; MicroDoc
//    reopens on the subject it was last on, which the runner chooses beforehand: preparing the ground, not
//    navigation), then taps or swipes its way there, finding every button by its accessibility name (the name
//    VoiceOver reads) and acting only on what is on screen. Before auditing it proves it arrived (something only that
//    screen shows, ON SCREEN: the pagers keep their neighbours in the tree, off screen), and before the last step it
//    proves that proof was NOT already true. Then `performAccessibilityAudit(for: .all)`, a walk of the tree, and a
//    list of pressables under 44 x 44 pt.
//  - testNextPageAction: whether the subject's "Next page" accessibility action moves the page, done the way a
//    VoiceOver user does it (XCUITest has no public call that performs a named custom action): VoiceOver on, one
//    touch on the cover's headline (focus), one flick down (the Actions rotor), one double-tap; then is page 2 on
//    screen? VoiceOver is turned off again, whatever happens.
//  - testVoiceOverForwardWalk: what VoiceOver reads moving forward from the cover (not run by default).
//  - testWalk / testAudit: attach to whatever MicroDoc screen is in front and read it; they never launch or press.
//
//  HOW IT IS RUN: by a script (the runner) that opens a chosen card first. TEST_RUNNER_MICRODOC_SCREENS=<tags> picks screens (default: every screen
//  except "end", which needs the last subject as its starting point; the runner does that as a second pass).
//
import XCTest

final class MicroDocAuditTests: XCTestCase {

    private static let bundleID = "com.MarkFriedlander.MicroDoc"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - The audit of record: by taps

    /// What identifies an element on screen, by the names a person and VoiceOver use.
    enum Marker: CustomStringConvertible {
        case button(String), buttonPrefix(String), buttonSuffix(String), buttonContains(String)
        case text(String), textPrefix(String), textMatches(String), anyLabel(String)
        case buttonMatches(String)      // a button whose name fits a pattern
        case field                      // the one box to type in on this screen
        case tallButton                 // a button at least 110 pt high: on a cover, only the picture

        var description: String {
            switch self {
            case .button(let s): return "button \"\(s)\""
            case .buttonPrefix(let s): return "button starting \"\(s)\""
            case .buttonSuffix(let s): return "button ending \"\(s)\" (any case)"
            case .buttonContains(let s): return "button containing \"\(s)\""
            case .text(let s): return "text \"\(s)\""
            case .textPrefix(let s): return "text starting \"\(s)\""
            case .textMatches(let s): return "text matching /\(s)/"
            case .anyLabel(let s): return "element \"\(s)\""
            case .buttonMatches(let s): return "button matching /\(s)/"
            case .field: return "the box to type in"
            case .tallButton: return "the picture (a button at least 110 pt high)"
            }
        }

        @MainActor func query(in app: XCUIApplication) -> XCUIElementQuery {
            switch self {
            case .button(let s): return app.buttons.matching(NSPredicate(format: "label == %@", s))
            case .buttonPrefix(let s): return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", s))
            case .buttonSuffix(let s): return app.buttons.matching(NSPredicate(format: "label ENDSWITH[c] %@", s))
            case .buttonContains(let s): return app.buttons.matching(NSPredicate(format: "label CONTAINS %@", s))
            // The page count is one element of its own kind (a stack with a spoken name), not a plain text.
            case .text(let s) where s.hasPrefix("Page "), .textPrefix(let s) where s.hasPrefix("Page "):
                return app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", s))
            case .text(let s): return app.staticTexts.matching(NSPredicate(format: "label == %@", s))
            case .textPrefix(let s): return app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", s))
            case .textMatches(let s): return app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", s))
            case .anyLabel(let s): return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", s))
            case .buttonMatches(let s): return app.buttons.matching(NSPredicate(format: "label MATCHES %@", s))
            case .field: return app.descendants(matching: .any).matching(NSPredicate(format: "elementType == %d OR elementType == %d",
                                    XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue))
            case .tallButton: return app.buttons
            }
        }

        /// The first match whose centre is on the screen, or nil. MicroDoc's pagers keep the neighbouring pages and
        /// subjects in the tree, off screen, so "exists" alone would find the next page's copy of a name.
        @MainActor func onScreen(in app: XCUIApplication) -> XCUIElement? {
            let screen = app.frame
            for el in query(in: app).allElementsBoundByIndex.prefix(40) {
                let f = el.frame
                if case .tallButton = self, f.height < 110 { continue }
                if !f.isEmpty, screen.contains(CGPoint(x: f.midX, y: f.midY)) { return el }
            }
            return nil
        }

        @MainActor func isOnScreen(in app: XCUIApplication) -> Bool { onScreen(in: app) != nil }
        /// Anywhere in the tree (on screen or not): for an element further down a page, to be scrolled to.
        @MainActor func exists(in app: XCUIApplication) -> Bool { query(in: app).firstMatch.exists }
    }

    enum Direction: String { case left, right, up, down }

    /// One step a person takes: one tap on a named element, or one swipe across the page, after which `arrives`
    /// (something the swipe must bring on screen) shows whether it moved. Or some words typed into a box.
    enum Step: CustomStringConvertible {
        case tap(Marker)
        case swipe(Direction, arrives: Marker)
        case type(String, into: Marker)
        var description: String {
            switch self {
            case .tap(let m): return "tap \(m)"
            case .swipe(let d, let m): return "swipe \(d.rawValue) (to bring \(m) on screen)"
            case .type(let s, let m): return "type \"\(s)\" into \(m)"
            }
        }
    }

    /// One screen: the steps that reach it from a fresh launch, and what only that screen shows (on screen).
    struct Route {
        let tag: String
        var steps: [Step]
        var proof: [Marker]
        var absent: [Marker] = []
        /// The closing page: the steps are worked out after launch from the cover's "Page 1 of N" (N-1 swipes left,
        /// each proven by "Page k of N"); the proof is "Page N of N".
        var toLastPage = false
        /// Attach to the MicroDoc already running (activate, not launch). Only for "end": the reading order is dealt
        /// afresh at every launch (2026-12-17: the last subject was MD000331, MD000055, MD810202 on three launches), so
        /// the last subject can be chosen only in the running app, which the runner prepares just before.
        var attach = false
        /// Settings for this launch only (never saved): `-key value`, which UserDefaults reads before anything stored.
        var arguments: [String] = []
        /// Run only when asked for by name: it leaves something behind, or the runner must prepare it.
        var onRequest = false
    }

    /// The canon button in a subject's footer (and on the end page). CardView names it "MicroDoc NNN, My Canon"; the
    /// tree of the build of 2026-12-17 reports "MY CANON" (the footer's textCase capitalises it; an earlier build on
    /// the phone reported "MICRODOC 282, MY CANON"), so it is matched by its end, in any case.
    static let canonButton = Marker.buttonSuffix("My Canon")
    /// A browse list's count line: "3 of 20 read" (CanonView list), whatever the case it is drawn in.
    static let listCount = Marker.textMatches("(?i)\\d+ of \\d+ read")

    /// The screens, each reached the way a person reaches it. Start: the cover of the subject the runner chose.
    static let routes: [Route] = [
        Route(tag: "cover", steps: [], proof: [.textPrefix("Page 1 of "), canonButton]),
        Route(tag: "story", steps: [.swipe(.left, arrives: .textPrefix("Page 2 of ")),
                                    .swipe(.left, arrives: .textPrefix("Page 3 of "))],
              proof: [.textPrefix("Page 3 of ")]),
        Route(tag: "closing", steps: [], proof: [], toLastPage: true),
        Route(tag: "sources", steps: [.tap(.button("Sources"))], proof: [.text("SOURCES"), .text("Further")]),
        Route(tag: "canon", steps: [.tap(canonButton)], proof: [.text("My Canon.")]),
        Route(tag: "canon-category", steps: [.tap(canonButton), .tap(.buttonPrefix("Science,"))],
              proof: [.text("Science"), listCount]),
        Route(tag: "guide", steps: [.tap(canonButton), .tap(.buttonPrefix("How MicroDoc works"))],
              proof: [.text("How MicroDoc works"), .buttonPrefix("Show me the swipes again")]),
        Route(tag: "packs", steps: [.tap(canonButton), .tap(.buttonContains(" cards from "))], proof: [.text("Packs")]),
        Route(tag: "commission", steps: [.tap(canonButton), .tap(.buttonPrefix("Commission a pack"))],
              proof: [.text("COMMISSION A PACK"), .text("What would you like to learn about?")]),
        Route(tag: "browse-category", steps: [.tap(.button("Science"))], proof: [.text("Science"), listCount]),
        Route(tag: "browse-era", steps: [.tap(.button("1831"))], proof: [.text("1800s"), listCount]),
        // Needs the LAST subject as the starting point (the runner's second pass): one swipe up past it.
        Route(tag: "end", steps: [.swipe(.up, arrives: .text("END OF THE LIBRARY"))],
              proof: [.text("END OF THE LIBRARY"), .textPrefix("You\u{2019}ve reached the end")], attach: true),

        // Added 2026-12-31: the screens no audit had reached. Not run yet.
        Route(tag: "welcome-1", steps: toWelcome, proof: [.text("WELCOME"), .text("Page 1 of 4")]),
        Route(tag: "welcome-2", steps: toWelcome + [.swipe(.left, arrives: .text("Page 2 of 4"))],
              proof: [.text("WELCOME"), .text("Page 2 of 4")]),
        Route(tag: "welcome-3", steps: toWelcome + [.swipe(.left, arrives: .text("Page 2 of 4")), .swipe(.left, arrives: .text("Page 3 of 4"))],
              proof: [.text("WELCOME"), .text("Page 3 of 4")]),
        Route(tag: "welcome-4", steps: toWelcome + [.swipe(.left, arrives: .text("Page 2 of 4")), .swipe(.left, arrives: .text("Page 3 of 4")), .swipe(.left, arrives: .text("Page 4 of 4"))],
              proof: [.text("WELCOME"), .text("Page 4 of 4")]),
        // The switch itself is never tapped: on the phone that would start a real copy.
        Route(tag: "icloud", steps: [.tap(canonButton), .tap(.buttonPrefix("iCloud"))], proof: [.text("iCloud.")]),
        // An added pack's page. Needs that pack in the library: run "import" or "pack-check" first.
        Route(tag: "added-pack", steps: [.tap(canonButton), .tap(.buttonContains(" cards from ")), .tap(.buttonPrefix("Machines"))],
              proof: [.buttonPrefix("Ask an AI to check it"), listCount], onRequest: true),
        Route(tag: "drawings", steps: [.tap(canonButton), .tap(.buttonPrefix("Browse by drawing"))], proof: [.text("By drawing.")]),
        Route(tag: "picture", steps: [.tap(.tallButton)], proof: [.buttonMatches("(?i)done")]),   // the test still lists the card behind it; VoiceOver doesn't
        Route(tag: "your-ais", steps: [.tap(canonButton), .tap(.buttonPrefix("Your AIs"))], proof: [.text("Your AIs.")]),
        // The page for a key. Nothing is ever typed here.
        Route(tag: "claude-key", steps: [.tap(canonButton), .tap(.buttonPrefix("Your AIs")), .tap(.buttonMatches("(Add a|Replace the) key"))],
              proof: [.text("Your Claude key.")]),
        // The question before sending. It must NEVER be answered "Send": that starts real work on a paid plan. The
        // launch setting makes MicroDoc forget, for this launch only, that Send was ever agreed to, so the row can only
        // ask. The next screen starts MicroDoc afresh, which closes the question unanswered. ChatGPT's row, because it
        // asks before any sign-in; Claude's is the same alert.
        Route(tag: "before-sending", steps: toTopic + [.tap(.buttonPrefix("ChatGPT"))],
              proof: [.text("Send to ChatGPT?"), .button("Not now")],
              arguments: ["-sending.ok.writing.ChatGPT", "NO"], onRequest: true),
        // A pack's own page, waiting for another AI: free. Leaves a pack under "In the making" and a prompt on the clipboard.
        Route(tag: "pack-page", steps: toTopic + [.tap(.buttonMatches("(ChatGPT or a|A)nother AI.*"))], proof: [.text("Being written.")],
              onRequest: true),
        // The runner opens these three in the running app first.
        Route(tag: "import", steps: [], proof: [.text("NEW PACK")], attach: true, onRequest: true),
        Route(tag: "pack-check", steps: [], proof: [.textMatches("Your \\d+ cards are here\\.|Ask another AI\\?|Ready to read\\.")],
              attach: true, onRequest: true),
        Route(tag: "returning", steps: [.swipe(.up, arrives: .buttonContains("WHAT DO YOU REMEMBER?"))],
              proof: [.buttonContains("WHAT DO YOU REMEMBER?")], attach: true, onRequest: true),
    ]
    static let toWelcome: [Step] = [.tap(canonButton), .tap(.buttonPrefix("How MicroDoc works")), .tap(.button("Show me the swipes again"))]
    static let toTopic: [Step] = [.tap(canonButton), .tap(.buttonPrefix("Commission a pack")), .type("lighthouses", into: .field)]
    static let defaultScreens = routes.filter { $0.tag != "end" && !$0.onRequest }.map(\.tag)

    /// What happened on one screen, attached as `summary-<tag>.json` the moment the screen is done.
    struct Outcome {
        var tag: String
        var status = "not-run"     // reached | unreachable | wrong-screen | audit-failed | interrupted
        var reason = ""
        var startedOn = ""         // the headline on screen after launch, when it is the expected subject's
        var startedOnExpected: Bool? = nil
        var steps: [String] = []
        var scrolls = 0
        var stepSeconds: [Double] = []
        var interruptions: [String] = []
        var proofAfterAudit: Bool? = nil
        var auditIssues: Int? = nil

        var row: [String: Any] {
            var r: [String: Any] = ["screen": tag, "status": status, "reason": reason, "startedOn": startedOn,
                                    "startedOnExpected": startedOnExpected as Any,
                                    "steps": steps, "scrolls": scrolls, "stepSeconds": stepSeconds,
                                    "interruptions": interruptions]
            if let p = proofAfterAudit { r["proofAfterAudit"] = p }
            if let n = auditIssues { r["auditIssues"] = n }
            return r
        }
    }

    @MainActor
    func testAuditByTaps() throws {
        continueAfterFailure = true   // one unreachable screen must not stop the rest; nothing here asserts blindly
        let env = ProcessInfo.processInfo.environment
        let raw = env["MICRODOC_SCREENS"] ?? "all"
        let wanted = raw == "all" ? Self.defaultScreens
            : raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let known = Set(Self.routes.map(\.tag))
        let unknown = wanted.filter { !known.contains($0) }
        guard unknown.isEmpty else {
            try attachJSON(["error": "unknown screens", "unknown": unknown, "known": Self.routes.map(\.tag)],
                           named: "run-summary.json")
            XCTFail("Unknown screen names: \(unknown). Known: \(Self.routes.map(\.tag))")
            return
        }
        // Self-tests of this tool (prove it tells the truth); never set for a real audit.
        let skipLast = env["MICRODOC_SKIP_LAST_STEP"] == "1"   // must give wrong-screen
        let misspell = env["MICRODOC_MISSPELL_LAST_TAP"] == "1" // must give unreachable

        let routes = Self.routes.filter { wanted.contains($0.tag) }
        var outcomes: [Outcome] = []
        for route in routes {
            // A tap that lands on another app's overlay (a Live Activity, a notification) sends MicroDoc to the
            // background; that screen is redone from a fresh launch, at most twice, and every interruption recorded.
            // Not a second tap on MicroDoc: the tap never reached it (Thomas, 2026-11-15).
            var interruptions: [String] = []
            var outcome = visit(route, skipLast: skipLast, misspell: misspell)
            while outcome.status == "interrupted" && interruptions.count < 2 {
                interruptions.append(outcome.reason)
                outcome = visit(route, skipLast: skipLast, misspell: misspell)
            }
            if outcome.status == "interrupted" { interruptions.append(outcome.reason) }
            outcome.interruptions = interruptions
            outcomes.append(outcome)
            try attachJSON(outcome.row, named: "summary-\(route.tag).json")
        }
        let run: [String: Any] = [
            "screens": outcomes.map(\.row),
            "selfTest": skipLast ? "skip-last-step" : (misspell ? "misspell-last-tap" : "none"),
            "device": UIDevice.current.name,
            "system": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            // The test runner's own reading of the system text size (it follows the phone's setting).
            "runnerContentSize": UIApplication.shared.preferredContentSizeCategory.rawValue,
        ]
        try attachJSON(run, named: "run-summary.json")
        let notReached = outcomes.filter { $0.status != "reached" }
        if !notReached.isEmpty {
            XCTFail("Not audited: " + notReached.map { "\($0.tag) (\($0.status): \($0.reason))" }.joined(separator: "; "))
        }
    }

    @MainActor
    static func microdoc() -> XCUIApplication { XCUIApplication(bundleIdentifier: bundleID) }

    /// One screen, from a fresh launch to its audit. Never throws: every way it can go wrong is an outcome.
    @MainActor
    private func visit(_ route: Route, skipLast: Bool, misspell: Bool) -> Outcome {
        var out = Outcome(tag: route.tag)
        func fail(_ status: String, _ reason: String) -> Outcome {
            out.status = status; out.reason = reason
            attachScreenshot(named: "screen-\(route.tag)-\(status.uppercased()).png")
            return out
        }
        let app = Self.microdoc()
        if route.attach {
            guard app.state != .notRunning else { return fail("unreachable", "MicroDoc is not running to attach to") }
            app.activate()   // the running app the runner prepared (see Route.attach)
        } else {
            app.launchArguments += route.arguments
            app.launch()   // a fresh start, as a person opens the app (each screen starts clean)
        }
        guard app.wait(for: .runningForeground, timeout: 15) else {
            return fail("unreachable", "MicroDoc did not come to the foreground after launch")
        }
        // Ready when the subject's footer is on screen (a person waits for the page to appear; no taps before).
        let start = Date()
        var footer: XCUIElement?
        while Date().timeIntervalSince(start) < 15 {
            footer = Self.canonButton.onScreen(in: app)
            // A page the runner opened over the reader hides the footer: its own proof will do.
            if footer == nil, route.attach, route.steps.isEmpty { footer = route.proof.first?.onScreen(in: app) }
            if footer != nil { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        guard footer != nil else {
            // What the test saw, for the record: the matches of the footer's name and where they were.
            let seen = Self.canonButton.query(in: app).allElementsBoundByIndex.prefix(10)
                .map { "\($0.label) @ \(Self.frameRow($0.frame))" }
            try? attachJSON(["appFrame": Self.frameRow(app.frame), "footerMatches": seen],
                            named: "launch-\(route.tag)-NOFOOTER.json")
            if let walk = try? walkRows(app) { try? attachJSON(walk, named: "walk-\(route.tag)-AT-FAILURE.json") }
            return fail("unreachable", "no subject (or end page) on screen 15 s after launch (matches of "
                        + "\(Self.canonButton): \(seen.isEmpty ? "none" : seen.joined(separator: "; ")))")
        }
        // Which subject it opened on: the runner passes the starting subject's headline (the cover shows it).
        if let headline = ProcessInfo.processInfo.environment["MICRODOC_START_HEADLINE"], !headline.isEmpty {
            let seen = Marker.text(headline).isOnScreen(in: app)
            out.startedOnExpected = seen
            out.startedOn = seen ? headline : "not the expected subject (no \"\(headline)\" on screen)"
        }

        var route = route
        if route.toLastPage {
            // "Page 1 of N" on the cover says how many swipes the last page is.
            guard let first = Marker.textPrefix("Page 1 of ").onScreen(in: app),
                  let n = Int(first.label.split(separator: " ").last ?? "") , n > 1 else {
                return fail("unreachable", "no \"Page 1 of N\" on the cover: this subject has one page, or the cover is not showing")
            }
            route.steps = (2...n).map { .swipe(.left, arrives: .text("Page \($0) of \(n)")) }
            route.proof = [.text("Page \(n) of \(n)")]
        }
        var steps = route.steps
        if misspell, let last = steps.popLast() {
            if case .tap(let m) = last { steps.append(.tap(.button("zz-\(m)"))) } else { steps.append(last) }
        }

        for (i, step) in steps.enumerated() {
            let isLast = i == steps.count - 1
            if isLast && !route.proof.isEmpty && proofHolds(route, in: app) {
                // The guard: the target's proof must NOT be true before the last step, or the screen before would be
                // audited under the target's name.
                return fail("wrong-screen", "the proof was already true before the last step (\(step)); proof not specific")
            }
            if isLast && skipLast { break }
            let before = screenNames(app)
            let acted: Date
            switch step {
            case .tap(let marker):
                guard marker.exists(in: app) || marker.query(in: app).firstMatch.waitForExistence(timeout: 5) else {
                    return fail("unreachable", "no \(marker) on screen to tap")
                }
                var target = marker.onScreen(in: app)
                if target == nil || !(target!.isHittable) {
                    if let why = scrollUntilOnScreen(marker, in: app, outcome: &out) {
                        return fail("unreachable", "\(marker) exists but could not be brought on screen: \(why)")
                    }
                    target = marker.onScreen(in: app)
                }
                guard let el = target else { return fail("unreachable", "\(marker) is not on screen") }
                el.tap()
                acted = Date()
            case .type(let words, let marker):
                guard marker.query(in: app).firstMatch.waitForExistence(timeout: 5), let box = marker.onScreen(in: app) else {
                    return fail("unreachable", "no \(marker) on screen to type in")
                }
                box.tap()
                box.typeText(words)
                acted = Date()
            case .swipe(let dir, _):
                switch dir {
                case .left: app.swipeLeft()
                case .right: app.swipeRight()
                case .up: app.swipeUp()
                case .down: app.swipeDown()
                }
                acted = Date()
            }
            out.steps.append(step.description)
            let interrupted = "another app came to the front after the step \(step) (a system overlay took it)"
            // Did the step move the screen? ONE step, never a second: a step that moves nothing is a finding.
            let moved: () -> Bool = {
                if case .swipe(_, let arrives) = step { return arrives.isOnScreen(in: app) }
                if isLast { return self.proofHolds(route, in: app) }
                switch steps[i + 1] {
                case .tap(let next), .type(_, let next): return next.exists(in: app)
                case .swipe: break
                }
                return self.screenNames(app) != before
            }
            let waitLimit: TimeInterval = 10
            var didMove = false
            repeat {
                if app.state != .runningForeground { return fail("interrupted", interrupted) }
                if moved() { didMove = true; break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            } while Date().timeIntervalSince(acted) < waitLimit
            if app.state != .runningForeground { return fail("interrupted", interrupted) }
            if !didMove {
                let expected: String
                if case .swipe(_, let arrives) = step { expected = arrives.description }
                else if isLast { expected = "the screen's proof (\(route.proof.map(\.description).joined(separator: ", ")))" }
                else { expected = "\(steps[i + 1])" }
                if screenNames(app) == before {
                    return fail("unreachable", "the step \(step) did not move the screen (waited \(Int(waitLimit)) s, "
                                + "done once; nothing on screen changed)")
                }
                return fail("wrong-screen", "the step \(step) changed the screen, but \(expected) never appeared in "
                            + "\(Int(waitLimit)) s (done once): it went somewhere else, or the test's marker is wrong; "
                            + "see the picture")
            }
            out.stepSeconds.append((Date().timeIntervalSince(acted) * 100).rounded() / 100)
            // A paging swipe is proven as soon as the new page's number is on screen; let the page come to rest
            // before the next step, as a person's eye does.
            // The same after a tap that closes a page, when a swipe comes next, and after typing.
            var rest = false
            if case .swipe = step { rest = true }
            if case .type = step { rest = true }
            if !isLast, case .swipe = steps[i + 1] { rest = true }
            if rest { RunLoop.current.run(until: Date().addingTimeInterval(0.8)) }
        }

        guard waitForProof(route, in: app, timeout: 5) else {
            return fail("wrong-screen", "after the steps, not on screen: "
                        + route.proof.filter { !$0.isOnScreen(in: app) }.map(\.description).joined(separator: ", ")
                        + route.absent.filter { $0.isOnScreen(in: app) }.map { "; on screen but must not be: \($0)" }.joined())
        }
        // Sheets and pages finish their animation before the picture and the audit.
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        attachScreenshot(named: "screen-\(route.tag).png")

        do {
            let issues = try auditRows(app)
            out.auditIssues = (issues["issues"] as? [[String: Any]])?.count
            try attachJSON(issues.merging(["screen": route.tag]) { a, _ in a }, named: "audit-\(route.tag).json")
            let walk = try walkRows(app)
            try attachJSON(walk.merging(["screen": route.tag]) { a, _ in a }, named: "walk-\(route.tag).json")
        } catch {
            return fail("audit-failed", "\(error)")
        }
        // Still the same screen after the audit? (An audit that moved the screen would have read two screens.)
        out.proofAfterAudit = proofHolds(route, in: app)
        if out.proofAfterAudit != true { return fail("wrong-screen", "the proof no longer held after the audit") }
        if ProcessInfo.processInfo.environment["MICRODOC_VOICEOVER"] == "1" {
            try? attachJSON(voiceOverWalk(limit: route.tag == "drawings" ? 40 : 300).merging(["screen": route.tag]) { a, _ in a }, named: "voiceover-\(route.tag).json")
        }
        out.status = "reached"
        return out
    }

    /// What VoiceOver says at each stop of the screen now showing, to its last item. Switched off again after.
    @MainActor
    private func voiceOverWalk(limit: Int) -> [String: Any] {
        guard #available(iOS 27.0, *) else { return ["error": "XCUIVoiceOverService needs iOS 27"] }
        let service = XCUIDevice.shared.voiceOverService
        func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
        do {
            try service.enable()
            defer { try? service.disable() }
            pause(2)
            var first = try service.currentSpeech().utterance
            if first.hasPrefix("VoiceOver on") { pause(2); first = try service.currentSpeech().utterance }
            var stops = [first], ended = false
            for index in 1...limit {
                var said = try service.moveForward().utterance
                // A long page is built as it scrolls: give it a moment, step back and on again (twice, then believe it).
                var tries = 0
                while said.hasPrefix("Vertical scroll bar"), !said.contains("100%"), tries < 2 {
                    tries += 1; pause(1)
                    _ = try service.moveBackward()
                    said = try service.moveForward().utterance
                }
                // The end: the last item again. Two neighbours can say the same words, so only a second repeat counts.
                if said == stops.last { said = try service.moveForward().utterance }
                if said == stops.last || (said == first && index > 1) { ended = true; break }
                stops.append(said)
            }
            return ["count": stops.count, "stops": stops, "endReached": ended]
        } catch {
            return ["error": "\(error)"]
        }
    }

    /// The names of what is on screen now (texts and buttons whose centre is on screen), to tell a step that moved
    /// nothing from one that moved the screen somewhere unexpected.
    @MainActor
    private func screenNames(_ app: XCUIApplication) -> Set<String> {
        guard let snap = try? app.snapshot() else { return [] }
        let screen = snap.frame
        var names = Set<String>()
        func visit(_ n: XCUIElementSnapshot) {
            if (n.elementType == .staticText || n.elementType == .button) && !n.label.isEmpty,
               screen.contains(CGPoint(x: n.frame.midX, y: n.frame.midY)) {
                names.insert("\(n.elementType.rawValue):\(n.label)")
            }
            n.children.forEach(visit)
        }
        visit(snap)
        return names
    }

    @MainActor
    private func proofHolds(_ route: Route, in app: XCUIApplication) -> Bool {
        route.proof.allSatisfy { $0.isOnScreen(in: app) } && !route.absent.contains { $0.isOnScreen(in: app) }
    }

    @MainActor
    private func waitForProof(_ route: Route, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if proofHolds(route, in: app) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return false
    }

    /// Scrolls the page the way a person does, a slow upward drag from the left margin, until the element is on
    /// screen and hittable. Returns nil when it is, else why not. DOWN THE PAGE ONLY: every page here is opened fresh
    /// at its top, and a downward drag at the top of a sheet would pull the sheet closed. Every drag counts.
    @MainActor
    private func scrollUntilOnScreen(_ marker: Marker, in app: XCUIApplication, outcome: inout Outcome) -> String? {
        for _ in 0..<50 {
            let before = marker.query(in: app).firstMatch.frame
            let keys = app.keyboards.firstMatch.exists      // a drag that starts on the keyboard moves nothing
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: keys ? 0.55 : 0.75))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: keys ? 0.25 : 0.40))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            outcome.scrolls += 1
            guard marker.exists(in: app) else { return "it disappeared while scrolling (the page closed or changed)" }
            if let el = marker.onScreen(in: app), el.isHittable { return nil }
            if marker.query(in: app).firstMatch.frame == before {
                return "the page stopped moving (its end) with the element still off screen"
            }
        }
        return "still off screen after 50 drags down the page"
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    // MARK: - The "Next page" action, as VoiceOver does it

    /// VoiceOver on (XCUIVoiceOverService, iOS 27); ONE touch on the cover's headline (with VoiceOver on, a touch puts
    /// the focus there, as a VoiceOver user explores the screen); ONE flick down (VoiceOver's Actions rotor: the first
    /// action); ONE double-tap (performs it). Then: is "Page 2 of N" on screen? What VoiceOver said after each gesture
    /// is recorded (`next-page-action.json`), so what it offered is visible, not assumed. The focus is not moved by
    /// swiping forward: on 2026-12-17 forward moves from the cover went header to header across the pages
    /// (testVoiceOverForwardWalk) and never reached the text. VoiceOver is turned off again whatever happens.
    /// Attach to the running app (the runner put the reader on a page that scrolls at a
    /// large text size), swipe up ONCE as a person would, and record whether the next
    /// subject arrived or the swipe only scrolled the page. Question it answers: can a
    /// scrolling page trap the "next subject" swipe? (2026-12-17)
    @MainActor func testSwipeFromScrollingPage() throws {
        let app = Self.microdoc()
        guard app.state != .notRunning else { XCTFail("MicroDoc is not running to attach to"); return }
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 15)
        func headline() -> String {
            // The page count names the subject's length, and the first long text on screen names
            // the subject: together they change when the next subject arrives.
            let texts = app.staticTexts.allElementsBoundByIndex.filter { $0.frame.minY >= 0 && $0.frame.minY < app.frame.height }
            let count = texts.map(\.label).first { $0.hasPrefix("Page ") } ?? ""
            let first = texts.map(\.label).first { $0.count > 20 } ?? ""
            return count + " | " + first
        }
        let before = headline()
        app.swipeUp()
        sleep(2)
        let after = headline()
        try attachJSON(["before": before, "after": after, "moved": before != after], named: "swipe-from-scrolling-page.json")
        attachScreenshot(named: "swipe-after.png")
    }

    @MainActor
    func testNextPageAction() throws {
        var log: [String: Any] = [:]
        defer { try? attachJSON(log, named: "next-page-action.json") }
        guard #available(iOS 27.0, *) else { log["result"] = "not run: XCUIVoiceOverService needs iOS 27"; return }
        guard let (app, n) = launchOnCover(log: &log) else { return }
        guard let headline = ProcessInfo.processInfo.environment["MICRODOC_START_HEADLINE"], !headline.isEmpty,
              let target = Marker.text(headline).onScreen(in: app) else {
            log["result"] = "not run: the starting subject's headline is not on screen"
            attachScreenshot(named: "next-page-NOT-RUN.png"); return
        }
        let service = XCUIDevice.shared.voiceOverService
        try service.enable()
        defer {
            try? service.disable()
            log["voiceOverOffAfter"] = !service.isEnabled
        }
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        log["initialFocus"] = (try? service.currentSpeech().utterance) ?? "(no speech read)"
        // One touch on the headline: focus.
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        let focused = (try? service.currentSpeech().utterance) ?? "(no speech read)"
        log["focused"] = focused
        log["focusedMentionsActions"] = focused.lowercased().contains("action")
        // One flick down: with an element's actions, VoiceOver's rotor is on Actions and a flick down picks the first.
        // The actions in the order they are offered, until "Next page".
        var offered: [String] = []
        for _ in 0..<6 {
            target.swipeDown(velocity: .fast)
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            offered.append((try? service.currentSpeech().utterance) ?? "(no speech read)")
            if offered.last?.contains("Next page") == true { break }
        }
        log["afterFlick"] = offered
        // One double-tap: performs the chosen action.
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let page2 = Marker.text("Page 2 of \(n)")
        let t0 = Date()
        while !page2.isOnScreen(in: app) && Date().timeIntervalSince(t0) < 5 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        let moved = page2.isOnScreen(in: app)
        log["afterDoubleTap"] = (try? service.currentSpeech().utterance) ?? "(no speech read)"
        log["pagesOnScreen"] = (1...n).filter { Marker.text("Page \($0) of \(n)").isOnScreen(in: app) }
        log["result"] = moved ? "moved: \"Page 2 of \(n)\" is on screen after the action"
                              : "did not move: \"Page 2 of \(n)\" not on screen 5 s after the flick and double-tap"
        log["moved"] = moved
        attachScreenshot(named: moved ? "next-page-MOVED.png" : "next-page-DID-NOT-MOVE.png")
    }

    /// What VoiceOver reads as it moves forward from the cover, to the end of the page (at most 40 moves) (`voiceover-forward-walk.json`). Not run by
    /// default; kept to recheck the reading order after a fix (2026-12-17: header to header across the pages).
    @MainActor
    func testVoiceOverForwardWalk() throws {
        var log: [String: Any] = [:]
        defer { try? attachJSON(log, named: "voiceover-forward-walk.json") }
        guard #available(iOS 27.0, *) else { log["result"] = "not run: XCUIVoiceOverService needs iOS 27"; return }
        guard let (app, _) = launchOnCover(log: &log) else { return }
        let service = XCUIDevice.shared.voiceOverService
        try service.enable()
        defer { try? service.disable(); log["voiceOverOffAfter"] = !service.isEnabled }
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let first = (try? service.currentSpeech().utterance) ?? "(no speech read)"
        var spoken: [String] = [first]
        for index in 1...40 {
            let utterance = (try? service.moveForward().utterance) ?? "(no speech read)"
            // The end of the page: VoiceOver stays on the last stop and says it again, or comes round to the
            // start. Stop there (Thomas's walk, from Mark watching it repeat the last item, 2026-12-18).
            if utterance == spoken.last || (utterance == first && index > 1) { log["endedAt"] = index; break }
            spoken.append(utterance)
        }
        log["utterances"] = spoken
        log["pageOnScreenAfter"] = Marker.textPrefix("Page ").onScreen(in: app)?.label ?? ""
        attachScreenshot(named: "voiceover-forward-walk.png")
    }

    /// A fresh launch onto a multi-page cover: the app and its page count, or nil (with the reason in the log).
    @MainActor
    private func launchOnCover(log: inout [String: Any]) -> (XCUIApplication, Int)? {
        let app = Self.microdoc()
        app.launch()
        guard app.wait(for: .runningForeground, timeout: 15) else { log["result"] = "not run: no launch"; return nil }
        let page1 = Marker.textPrefix("Page 1 of ")
        let start = Date()
        while page1.onScreen(in: app) == nil && Date().timeIntervalSince(start) < 15 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        guard let first = page1.onScreen(in: app), let n = Int(first.label.split(separator: " ").last ?? "") else {
            log["result"] = "not run: no \"Page 1 of N\" on screen after launch (not on a multi-page cover)"
            attachScreenshot(named: "next-page-NOT-RUN.png"); return nil
        }
        if let headline = ProcessInfo.processInfo.environment["MICRODOC_START_HEADLINE"], !headline.isEmpty {
            log["startedOnExpected"] = Marker.text(headline).isOnScreen(in: app)
        }
        log["pages"] = n
        return (app, n)
    }

    // MARK: - Attach-only tests (whatever is in front)

    /// Every element of the accessibility tree for the running MicroDoc, as `walk-<screen>.json`.
    @MainActor
    func testWalk() throws {
        let app = runningMicroDoc()
        try attachJSON(try walkRows(app).merging(["screen": Self.screenTag]) { a, _ in a },
                       named: "walk-\(Self.screenTag).json")
        attachScreenshot(named: "walk-\(Self.screenTag).png")
    }

    /// Apple's accessibility audit on the screen in front, as `audit-<screen>.json`.
    @MainActor
    func testAudit() throws {
        let app = runningMicroDoc()
        try attachJSON(try auditRows(app).merging(["screen": Self.screenTag]) { a, _ in a },
                       named: "audit-\(Self.screenTag).json")
    }

    // MARK: - Shared helpers (Hal 4's and Thomas's walk and audit)

    /// Apple's accessibility audit (labels, contrast, hit size, Dynamic Type, clipped text and the rest). Every issue
    /// is recorded and returned as handled, so the audit reports what it finds and doesn't fail on it. Also lists
    /// every pressable thing under 44 x 44 pt from the same tree (Hal 4's addition; our reading, not Apple's), each
    /// marked whether it is on screen (the pagers keep off-screen neighbours in the tree).
    @MainActor
    func auditRows(_ app: XCUIApplication) throws -> [String: Any] {
        var issues: [[String: Any]] = []
        try app.performAccessibilityAudit(for: .all) { issue in
            var row: [String: Any] = [
                "type": Self.auditTypeName(issue.auditType),
                "typeRaw": issue.auditType.rawValue,
                "summary": issue.compactDescription,
                "detail": issue.detailedDescription,
                "issue": String(reflecting: issue),
            ]
            if let element = issue.element {
                row["element"] = [
                    "label": element.label,
                    "identifier": element.identifier,
                    "kind": Self.kindName(element.elementType),
                    "frame": Self.frameRow(element.frame),
                ]
            }
            issues.append(row)
            return true
        }
        var small: [[String: Any]] = []
        if let snapshot = try? app.snapshot() { Self.collectSmall(snapshot, screen: snapshot.frame, into: &small) }
        return ["count": issues.count, "issues": issues, "smallPressables": small]
    }

    /// Every element of the accessibility tree.
    @MainActor
    func walkRows(_ app: XCUIApplication) throws -> [String: Any] {
        let snapshot = try app.snapshot()
        var rows: [[String: Any]] = []
        Self.collect(snapshot, depth: 0, screen: snapshot.frame, into: &rows)
        return ["count": rows.count, "elements": rows]
    }

    /// The running MicroDoc, never a new one (attach-only tests).
    @MainActor
    func runningMicroDoc() -> XCUIApplication {
        let app = Self.microdoc()
        // A failure, not a skip: a walk of no MicroDoc must never read as a walk that found nothing.
        XCTAssertNotEqual(app.state, .notRunning, "MicroDoc is not running. Launch it first; this test never launches it.")
        return app
    }

    static var screenTag: String {
        let raw = ProcessInfo.processInfo.environment["MICRODOC_SCREEN"] ?? "screen"
        let safe = raw.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return safe.isEmpty ? "screen" : safe
    }

    func attachJSON(_ object: [String: Any], named name: String) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    static func onScreen(_ frame: CGRect, _ screen: CGRect) -> Bool {
        !frame.isEmpty && screen.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    static func collect(_ node: XCUIElementSnapshot, depth: Int, screen: CGRect, into rows: inout [[String: Any]]) {
        var row: [String: Any] = [
            "depth": depth,
            "kind": kindName(node.elementType),
            "label": node.label,
            "title": node.title,
            "identifier": node.identifier,
            "enabled": node.isEnabled,
            "selected": node.isSelected,
            "frame": frameRow(node.frame),
            "onScreen": onScreen(node.frame, screen),
        ]
        row["focused"] = node.hasFocus
        if let value = node.value { row["value"] = "\(value)" }
        if let placeholder = node.placeholderValue { row["placeholder"] = placeholder }
        rows.append(row)
        for child in node.children { collect(child, depth: depth + 1, screen: screen, into: &rows) }
    }

    /// Every button, switch, text field and the like whose frame is under 44 by 44 points (Apple's guideline for a
    /// target a finger can hit), with its name, place, and whether it is on screen.
    private static func collectSmall(_ node: XCUIElementSnapshot, screen: CGRect, into rows: inout [[String: Any]]) {
        let pressable: Set<XCUIElement.ElementType> = [.button, .switch, .slider, .stepper, .textField, .secureTextField,
                                                       .searchField, .textView, .menuItem, .link, .segmentedControl]
        if pressable.contains(node.elementType), node.frame.width < 44 || node.frame.height < 44 {
            rows.append(["kind": kindName(node.elementType), "label": node.label, "identifier": node.identifier,
                         "frame": frameRow(node.frame), "onScreen": onScreen(node.frame, screen)])
        }
        for child in node.children { collectSmall(child, screen: screen, into: &rows) }
    }

    static func frameRow(_ frame: CGRect) -> [String: Int] {
        ["x": Int(frame.origin.x.rounded()), "y": Int(frame.origin.y.rounded()),
         "w": Int(frame.size.width.rounded()), "h": Int(frame.size.height.rounded())]
    }

    /// The audit type's name as XCUIAccessibilityAuditType names it.
    private static func auditTypeName(_ t: XCUIAccessibilityAuditType) -> String {
        let names: [(XCUIAccessibilityAuditType, String)] = [
            (.contrast, "contrast"), (.elementDetection, "elementDetection"), (.hitRegion, "hitRegion"),
            (.sufficientElementDescription, "sufficientElementDescription"), (.dynamicType, "dynamicType"),
            (.textClipped, "textClipped"), (.trait, "trait"),
        ]
        let found = names.filter { t.contains($0.0) }.map(\.1)
        return found.isEmpty ? "type\(t.rawValue)" : found.joined(separator: "+")
    }

    /// The element kinds a screen reader tells apart, named as Hal 4's walk names them.
    private static func kindName(_ type: XCUIElement.ElementType) -> String {
        switch type {
        case .button: return "button"
        case .link: return "link"
        case .staticText: return "text"
        case .textField: return "textField"
        case .secureTextField: return "secureField"
        case .textView: return "textEditor"
        case .searchField: return "searchField"
        case .image: return "image"
        case .switch: return "switch"
        case .slider: return "slider"
        case .stepper: return "stepper"
        case .segmentedControl: return "segmented"
        case .picker, .pickerWheel: return "picker"
        case .menu, .menuItem, .menuButton: return "menu"
        case .cell: return "row"
        case .table, .collectionView, .scrollView: return "list"
        case .navigationBar, .toolbar, .tabBar: return "bar"
        case .alert, .sheet, .popover: return "layer"
        case .window: return "window"
        case .application: return "application"
        case .other: return "other"
        default: return "type\(type.rawValue)"
        }
    }
}

// MARK: - One real tap

extension MicroDocAuditTests {
    /// Attach to the running app and make ONE real touch on an on-screen element, as a finger would: a tap, or a press
    /// and hold (TEST_RUNNER_MICRODOC_HOLD=1). The element is found by its accessibility label
    /// (TEST_RUNNER_MICRODOC_TAP) among buttons, then any element. Whether the touch DID anything is judged outside,
    /// by the runner reading the app's state before and after; for a hold, this test also
    /// records whether a "Mark as read"/"Mark as unread" menu item appeared. Question it answers: does a finger reach
    /// this control? (2026-12-18: BACK did not respond to the owner's finger on the parked text engine.)
    @MainActor func testTapOne() throws {
        var log: [String: Any] = [:]
        defer { try? attachJSON(log, named: "tap-one.json") }
        let env = ProcessInfo.processInfo.environment
        let label = env["MICRODOC_TAP"] ?? ""
        let hold = env["MICRODOC_HOLD"] == "1"
        log["label"] = label; log["hold"] = hold
        let app = Self.microdoc()
        guard app.state != .notRunning else { log["result"] = "not running"; return }
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 15)
        sleep(1)
        let el = Marker.button(label).onScreen(in: app) ?? Marker.anyLabel(label).onScreen(in: app)
        guard let el else {
            log["result"] = "not found on screen"
            log["onScreenLabels"] = app.descendants(matching: .any).allElementsBoundByIndex.prefix(60)
                .filter { Self.onScreen($0.frame, app.frame) && !$0.label.isEmpty }.map { "\($0.elementType.rawValue):\($0.label)" }
            attachScreenshot(named: "tap-not-found.png"); return
        }
        log["frame"] = NSCoder.string(for: el.frame)
        log["hittable"] = el.isHittable
        if hold { el.press(forDuration: 1.2) } else { el.tap() }
        sleep(2)
        if hold {
            log["menuShown"] = Marker.button("Mark as read").isOnScreen(in: app) || Marker.button("Mark as unread").isOnScreen(in: app)
        }
        attachScreenshot(named: "tap-after.png")
        if hold { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap(); sleep(1) }
        log["result"] = "touched"
    }

    /// The movements the app makes by itself, one after the other, for a film: does Reduce Motion change them?
    /// It waits for each page; something outside opens them in turn and films the screen.
    @MainActor func testMotion() throws {
        let app = Self.microdoc()
        guard app.state != .notRunning else { XCTFail("not running"); return }
        app.activate()
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        func button(_ start: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", start)).firstMatch
        }
        XCTAssert(button("Done").waitForExistence(timeout: 30), "no full-screen picture"); sleep(1)
        middle.doubleTap(); sleep(2); middle.doubleTap(); sleep(2)
        button("Done").tap()
        let all = button("All sources checked")
        XCTAssert(all.waitForExistence(timeout: 30), "no sources page"); sleep(2)
        all.tap(); sleep(2); all.tap(); sleep(2)
        button("Done").tap()
        let veil = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Think it over")).firstMatch
        XCTAssert(veil.waitForExistence(timeout: 30), "no returning subject"); sleep(2)
        middle.tap(); sleep(2)
    }
}
