//  RatingAsk.swift — when MicroDoc asks Apple to offer a rating. The rules only, with every
//  fact passed in, so they can be tested without a phone.

import Foundation

// ==== LEGO START: 38 Rating Request (When to Ask) ====

/// Apple's own rating sheet, and nothing of ours around it (owner, 2026-12-29; rule from the
/// Studio, lessons from Thomas). Apple decides whether it appears, at most three times a year,
/// and tells the app nothing back, so nothing may depend on it. MicroDoc asks only on a
/// subject's last page, after a quiet stay there; never on the way to the next subject, over
/// anything open, while an AI is at work on a pack, or from a button.
enum RatingAsk {
    static let subjectsFinished = 10
    static let differentDays = 3
    static let sinceTheFirst: TimeInterval = 7 * 86_400
    /// How long you stay on the last page before the request: time to read the closing thought.
    static let quietSeconds: TimeInterval = 8

    /// Only a copy from the App Store can be rated, so only a build made for it asks.
    #if APP_STORE
    static let isStoreBuild = true
    #else
    static let isStoreBuild = false
    #endif

    struct Facts {
        var storeBuild: Bool
        var appInFront: Bool
        var onLastPage: Bool
        var somethingOpen: Bool
        var packBusy: Bool
        /// With VoiceOver the sheet would cut off the page being read aloud: never then.
        var voiceOver: Bool
        /// When each finished subject was first finished (from the reading marks).
        var finished: [Date]
        var askedVersion: String?
        var version: String
        var now = Date()
    }

    enum Verdict: String {
        case ask, notFromTheStore, notInFront, notOnALastPage, somethingOpen, packBusy, voiceOver
        case tooFewSubjects, tooFewDays, tooSoon, askedInThisVersion
    }

    /// The one decision: the first rule that isn't met is the reason.
    static func verdict(_ f: Facts, calendar: Calendar = .current) -> Verdict {
        if !f.storeBuild { return .notFromTheStore }
        if f.askedVersion == f.version { return .askedInThisVersion }
        if !f.appInFront { return .notInFront }
        if !f.onLastPage { return .notOnALastPage }
        if f.somethingOpen { return .somethingOpen }
        if f.packBusy { return .packBusy }
        if f.voiceOver { return .voiceOver }
        guard f.finished.count >= subjectsFinished, let first = f.finished.min() else { return .tooFewSubjects }
        if Set(f.finished.map { calendar.startOfDay(for: $0) }).count < differentDays { return .tooFewDays }
        if f.now.timeIntervalSince(first) < sinceTheFirst { return .tooSoon }
        return .ask
    }

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    static var askedVersion: String? {
        get { UserDefaults.standard.string(forKey: "rating.askedVersion") }
        set { UserDefaults.standard.set(newValue, forKey: "rating.askedVersion") }
    }
}

// ==== LEGO END: 38 Rating Request (When to Ask) ====
