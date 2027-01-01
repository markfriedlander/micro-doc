//  BeforeSending.swift — before the first question to an AI, MicroDoc says what it will
//  send and to whom, and waits for a yes (Apple's guideline 5.1.2(i); owner, 2026-12-29).

import SwiftUI

// ==== LEGO START: 40 Before Sending (What Goes Where, Asked Once) ====

/// A question about to go out: to which AI, for what, and what to do on a yes.
struct Sending {
    enum Purpose: String { case writing, checking }
    let ai: AI, purpose: Purpose
    let go: () -> Void

    private var key: String { "sending.ok.\(purpose.rawValue).\(ai.rawValue)" }
    /// Said yes before: once for each AI and each purpose.
    var agreed: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    var words: String {
        var to = "Anthropic, using your key"
        switch purpose {
        case .writing: return "This sends your topic to \(to). The list of subjects in your library goes with it, so you don\u{2019}t end up with duplicates. What you\u{2019}ve read stays on this phone."
        case .checking: return "This sends this pack\u{2019}s cards to \(to)."
        }
    }
}

private struct BeforeSending: ViewModifier {
    @Binding var sending: Sending?
    func body(content: Content) -> some View {
        content.alert("Send to \(sending?.ai.rawValue ?? "the AI")?",
                      isPresented: Binding(get: { sending != nil }, set: { if !$0 { sending = nil } }), presenting: sending) { s in
            Button("Send") { s.agreed = true; s.go() }
            Button("Not now", role: .cancel) {}
        } message: { Text($0.words) }
    }
}

extension View {
    /// Shows the question whenever `sending` is set.
    func asksBeforeSending(_ sending: Binding<Sending?>) -> some View { modifier(BeforeSending(sending: sending)) }
}

extension Binding where Value == Sending? {
    /// Straight on if you have agreed before; otherwise ask first.
    func ask(_ ai: AI, _ purpose: Sending.Purpose, _ go: @escaping () -> Void) {
        let s = Sending(ai: ai, purpose: purpose, go: go)
        if s.agreed { go() } else { wrappedValue = s }
    }
}

// ==== LEGO END: 40 Before Sending (What Goes Where, Asked Once) ====
