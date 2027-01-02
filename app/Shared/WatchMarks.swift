//  WatchMarks.swift — what you read on the Watch, and how the phone hears of it. The rule only, so that it can be
//  tried on the Mac (tools/test_watchmarks.sh). The phone keeps your history; the Watch keeps what it hasn't
//  confirmed yet, and sends all of that each time, so nothing is lost and nothing counts twice.

import Foundation

// ==== LEGO START: 57 Watch Marks (What You Read on the Watch, Until the Phone Has It; What Comes Next) ====

struct WatchMarks: Codable, Equatable {
    struct Mark: Codable, Equatable { var n: Int; var t: Int; var read: Bool }      // read, or only seen
    /// From the Watch: everything the phone hasn't confirmed.
    struct Letter: Codable, Equatable { var v = 1; var name: String; var marks: [String: Mark] }
    /// From the phone: every story you've read, and how far it has heard which Watch.
    struct Answer: Codable, Equatable { var v = 1; var read: [String]; var name: String?; var heard = 0 }

    /// This Watch, so that one set up anew isn't taken for the old one.
    var name = UUID().uuidString
    private(set) var last = 0
    private(set) var waiting: [String: Mark] = [:]
    private(set) var read: Set<String> = []

    func isRead(_ id: String) -> Bool { waiting[id]?.read ?? false || read.contains(id) }
    var letter: Letter? { waiting.isEmpty ? nil : Letter(name: name, marks: waiting) }

    /// True if there is something new to tell.
    mutating func note(_ id: String, read isRead: Bool, at t: Date) -> Bool {
        guard !self.isRead(id), isRead || waiting[id] == nil else { return false }
        last += 1
        waiting[id] = Mark(n: last, t: Int(t.timeIntervalSince1970), read: isRead)
        return true
    }

    mutating func hear(_ a: Answer) {
        read = Set(a.read)
        if a.name == name { waiting = waiting.filter { $0.value.n > a.heard } }
    }
}

/// What comes next on the Watch.
enum WatchOrder {
    /// Stories you've read wait behind those you haven't. Of your own packs' cards, one comes about every five stories
    /// until you've been through them (Mark, 2027-01-01): there is no list on the Watch to look them up in.
    /// Dealing again what was dealt changes nothing.
    static func dealt(_ ahead: [String], after passed: [String], mine: Set<String>, isRead: (String) -> Bool) -> [String] {
        let new = ahead.filter { !isRead($0) }
        var own = new.filter(mine.contains)[...], rest = new.filter { !mine.contains($0) }[...], out: [String] = []
        let between = own.isEmpty ? 0 : min(4, rest.count / own.count)
        var since = min(between, passed.reversed().prefix { !mine.contains($0) }.count)
        while !own.isEmpty || !rest.isEmpty {
            if rest.isEmpty || (since >= between && !own.isEmpty) { out.append(own.removeFirst()); since = 0 } else { out.append(rest.removeFirst()); since += 1 }
        }
        return out + ahead.filter(isRead)
    }
}

// ==== LEGO END: 57 Watch Marks (What You Read on the Watch, Until the Phone Has It; What Comes Next) ====
