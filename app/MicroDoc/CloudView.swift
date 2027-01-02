//  CloudView.swift — My Canon → iCloud: the switch, what is there, how to delete it, and one
//  plain line if something is in the way. Never a pop-up that wasn't asked for.

import SwiftUI

// ==== LEGO START: 44 iCloud's Own Page (Switch, State, Delete) ====

/// What the page says about the copy, in one place, so that it can be tested.
@MainActor enum CloudWords {
    static func status(_ c: CloudCopy) -> String {
        let here = Device.name
        if !c.isOn {
            switch c.notice {
            case .copyDeleted: return "The iCloud copy was deleted, so iCloud is off here. Everything you had is still on this \(here)."
            case .otherAccount: return "A different Apple Account is signed in. iCloud is off until you turn it on again, so your reading doesn\u{2019}t end up in someone else\u{2019}s iCloud."
            case .notDeleted: return notDeleted
            case nil: return c.copyIsThere ? "iCloud is off. Your last copy is still in your iCloud." : ""
            }
        }
        if c.notice == .notDeleted { return notDeleted }
        if !c.signedIn { return "This \(here) isn\u{2019}t signed in to iCloud. Once you sign in, in Settings, anything new will be copied." }
        if c.full { return "Your iCloud is full, so new reading isn\u{2019}t being copied. It\u{2019}s all still on this \(here), and will be copied when there\u{2019}s room." }
        let waiting = c.notes?.unsent.isEmpty == false
        // Without a connection nobody knows whether another device has news, so never "up to date".
        if !c.online { return ["No connection.", last(c), waiting || c.busy ? waits(c) : nil].compactMap { $0 }.joined(separator: " ") }
        if c.needsUpdate { return "One of your other devices has a newer MicroDoc. Update this one too, and they\u{2019}ll agree on everything again." }
        return c.busy || waiting || c.lastCopied == nil ? "Copying…" : ["Up to date.", last(c)].compactMap { $0 }.joined(separator: " ")
    }
    /// What is waiting for a connection, in the owner's own words (2027-01-01).
    private static func waits(_ c: CloudCopy) -> String {
        let unsent = c.notes?.unsent ?? []
        guard !unsent.isEmpty, !unsent.contains(where: { $0.hasPrefix(Notes.packName("")) }) else { return "Anything new will be copied when you\u{2019}re back online." }
        return "What you\u{2019}ve read\(c.lastCopied == nil ? "" : " since then") will be copied when you\u{2019}re back online."
    }
    private static let notDeleted = "The copy couldn\u{2019}t be deleted just now, and nothing has changed. Try again when there\u{2019}s a connection."

    /// "Last copied today at 9:38."
    static func last(_ c: CloudCopy) -> String? {
        c.lastCopied.map {
            let f = DateFormatter(); f.dateStyle = .long; f.timeStyle = .short; f.doesRelativeDateFormatting = true
            let day = f.string(from: $0)
            return "Last copied \(Calendar.current.isDateInToday($0) || Calendar.current.isDateInYesterday($0) ? day.prefix(1).lowercased() + day.dropFirst() : day)."
        }
    }
    static func whatIsThere(_ c: CloudCopy) -> String {
        let n = c.cardsRead, k = c.packCount
        return "\(c.broughtTogether ? "Brought together" : "In your iCloud"): \(n) \(n == 1 ? "card" : "cards") read, \(k) \(k == 1 ? "pack" : "packs")."
    }
}

/// The switch, here and in the welcome. Turning it off asks what should happen to the copy.
struct CloudSwitch: View {
    @Environment(\.palette) private var p
    @State private var turningOff = false
    private var cloud: CloudCopy { .shared }

    var body: some View {
        Toggle(isOn: Binding(get: { cloud.isOn }, set: { on in if on { Task { await cloud.turnOn() } } else { turningOff = true } })) {
            Text("Use iCloud").font(Typeface.body).foregroundStyle(p.body)
        }
        .tint(p.secondary).disabled(cloud.busy)
        .alert("Turn off iCloud?", isPresented: $turningOff) {
            Button("Keep the copy") { cloud.turnOff() }
            Button("Delete the copy", role: .destructive) { Task { await cloud.deleteCopy() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your reading and packs stay on this \(Device.name) either way. Keep the copy in your iCloud too?\n\nIf you delete it, iCloud also turns off on your other devices. They keep everything they have.")
        }
    }
}

struct CloudView: View {
    @Environment(\.palette) private var p
    @State private var deleting = false
    private var cloud: CloudCopy { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("iCloud.").pageTitle(p).padding(.top, 8).padding(.bottom, 12)
            words("Your devices agree on what you\u{2019}ve read, and a new one starts where you were.").padding(.bottom, 10)
            CloudSwitch().padding(.vertical, 8).overlay(alignment: .top) { Rectangle().fill(p.hairline).frame(height: 0.5) }.underline(p)
            let status = CloudWords.status(cloud)
            if !status.isEmpty {
                words(status).padding(.top, 16).accessibilityAddTraits(.updatesFrequently)
                if cloud.isOn, cloud.signedIn, !cloud.busy, cloud.lastCopied != nil {
                    if cloud.full, let last = CloudWords.last(cloud) { Text(last).smallNote(p).padding(.top, 8) }
                    Text(CloudWords.whatIsThere(cloud)).smallNote(p).padding(.top, 8)
                }
            }
            if cloud.copyIsThere {
                Button { deleting = true } label: {
                    HStack { Text("Delete the iCloud copy…"); Spacer() }.font(Typeface.body).foregroundStyle(p.body)
                        .padding(.vertical, 12).underline(p).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(cloud.busy).padding(.top, 14)
                (Text("Before you delete MicroDoc:").bold() + Text(" the copy stays in your iCloud, ready if you come back. If you\u{2019}d rather not keep it, delete it here first."))
                    .smallNote(p).padding(.top, 14)
            }
            if !cloud.isOn {
                (Text("Off:").bold() + Text(" everything stays on this \(Device.name).")).smallNote(p).padding(.top, 20)
                (Text("On:").bold() + Text(" a copy of your reading history and the packs you\u{2019}ve added is also kept in your own iCloud, where we can\u{2019}t see it.")).smallNote(p).padding(.top, 10)
                Text("The cards that come with MicroDoc aren\u{2019}t copied, because every device has them. Your AI sign-ins and keys stay on this \(Device.name).").smallNote(p).padding(.top, 10)
            }
        }
        .alert("Delete the iCloud copy?", isPresented: $deleting) {
            Button("Delete the copy", role: .destructive) { Task { await cloud.deleteCopy() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("iCloud turns off here and on your other devices. All of them keep everything they have.")
        }
        .onChange(of: CloudWords.status(cloud)) { _, now in if !now.isEmpty, now != "Copying…" { Announce.say(now) } }
    }

    private func words(_ s: String) -> some View {
        Text(s).font(Typeface.body).foregroundStyle(p.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
}

// ==== LEGO END: 44 iCloud's Own Page (Switch, State, Delete) ====
