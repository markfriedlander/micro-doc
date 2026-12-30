//  YourAIsView.swift — My Canon → Your AIs: which AIs MicroDoc may ask for you, and as whom.
//  Everything here can be changed later: another account, or none.

import SwiftUI

// ==== LEGO START: 34 Your AIs Page (Sign In, Key, Change, Remove) ====

struct YourAIsView: View {
    @Environment(\.palette) private var p
    @Environment(\.openURL) private var openURL
    @State private var busy = false
    @State private var addingKey = false
    @State private var removing = false
    private var claude: ClaudeAccount { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your AIs.").font(Typeface.endTitle).foregroundStyle(p.headline).padding(.top, 8)
            Text("MicroDoc can ask Claude for you, with no copying. ChatGPT and any other AI work by copying and pasting.").font(Typeface.body).foregroundStyle(p.body)
            Text("Claude").font(Typeface.body).fontWeight(.semibold).foregroundStyle(p.headline)
                .accessibilityAddTraits(.isHeader).padding(.top, 22)
            if let ending = claude.ending {
                Text("Using your key ending in \(ending). Anthropic bills it.").font(Typeface.body).foregroundStyle(p.body)
                if let spent = ClaudeSpent.words { Text(spent).smallNote(p) }
                modelRow(.claude)
                action("Replace the key") { addingKey = true }
                action("Remove the key") { removing = true }
            } else {
                Text("Uses your own key, which Anthropic bills. Checking ten cards costs \(AskTimes.cost(cards: 10, .claude)).").font(Typeface.body).foregroundStyle(p.body)
                action("Add a key", strong: true) { addingKey = true }
            }

            Text(keeps)
                .smallNote(p).padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(busy)
        .sheet(isPresented: $addingKey) { ClaudeKeyView().environment(\.palette, p) }
        .confirmationDialog("Remove your Claude key?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove the key", role: .destructive) { claude.remove() }
        } message: { Text("MicroDoc forgets it. The key itself goes on working until you delete it at Anthropic.") }
    }

    private var keeps: String {
        var s = "What MicroDoc keeps stays in this phone\u{2019}s Keychain."
        s += " Copying and pasting works without any of this."
        return s
    }

    /// Which model answers: MicroDoc's pick, or any the account offers.
    private func modelRow(_ ai: AI) -> some View {
        let c = ModelChoice.shared
        return Menu {
            Picker("Model", selection: Binding(get: { c.choice(ai) }, set: { c.choose($0, ai) })) {
                Text("MicroDoc\u{2019}s pick: \(c.automatic(ai).name)").tag(String?.none)
                ForEach(c.offered[ai] ?? [], id: \.id) { Text($0.name).tag(String?.some($0.id)) }
            }
        } label: {
            HStack { Text("Model"); Spacer(); Text(c.model(ai).name + " ›").foregroundStyle(p.secondary) }
                .font(Typeface.body).foregroundStyle(p.headline)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).underline(p).contentShape(Rectangle())
        }
        .task { try? await c.refresh(ai) }
    }

    private func action(_ s: String, strong: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(s, action: act).buttonStyle(.plain)
            .font(Typeface.body).fontWeight(strong ? .semibold : .regular).foregroundStyle(p.headline)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).underline(p).contentShape(Rectangle())
    }

}

/// Put in a key, or a new one in place of the old. It is tried before it is kept.
struct ClaudeKeyView: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var typed = ""
    @State private var busy = false
    @State private var note: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Your Claude key.").font(Typeface.endTitle).foregroundStyle(p.headline).padding(.top, 28)
                    Text("Paste the key you made at Anthropic. MicroDoc tries it, which is free, and keeps it in this phone\u{2019}s Keychain.")
                        .font(Typeface.body).foregroundStyle(p.body)
                    SecureField("Key", text: $typed)
                        .font(Typeface.body).foregroundStyle(p.headline)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused)
                        .submitLabel(.done).onSubmit(save)
                        .padding(.vertical, 12).underline(p)
                    if let note { Text(note).font(Typeface.body).foregroundStyle(p.body) }
                    Button("Make a key at Anthropic") { openURL(ClaudeAccount.keysURL) }
                        .smallNote(p).underline().frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            FitBar {
                Button("Cancel") { dismiss() }.frame(minHeight: 44)
            } trailing: {
                Button(busy ? "Trying it\u{2026}" : "Save", action: save).fontWeight(.semibold).frame(minHeight: 44)
                    .disabled(busy || typed.isEmpty)
            }
            .font(Typeface.body).foregroundStyle(p.headline).padding(.bottom, 16)
        }
        .buttonStyle(.plain).padding(.horizontal, 24)
        .background(p.background.ignoresSafeArea())
        .onAppear { focused = true }
    }

    private func save() {
        guard !busy, !typed.isEmpty else { return }
        Task {
            busy = true; note = nil
            do { try await ClaudeAccount.shared.keep(typed); typed = ""; Announce.say("Key saved"); dismiss() }
            catch { note = (error as? DirectError)?.words(.claude) ?? error.localizedDescription }
            busy = false
        }
    }
}

// ==== LEGO END: 34 Your AIs Page (Sign In, Key, Change, Remove) ====
