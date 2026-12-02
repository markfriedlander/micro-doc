//  ImportView.swift — what a pack will add, shown before anything changes.
//  Explicit confirmation; revisions only with consent; conflicts never applied.

import SwiftUI

// ==== LEGO START: 17 Import Preview (Counts, Consent, Result) ====

struct ImportView: View {
    let preview: ImportPreview
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var applyRevisions = false

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 0) {
            Text("NEW PACK").font(Typeface.label).tracking(1).foregroundStyle(p.secondary).padding(.top, 24)
            Text(preview.manifest.title).font(Typeface.endTitle).foregroundStyle(p.headline).padding(.top, 6).padding(.bottom, 16)

            if preview.alreadyInstalled {
                line("This pack is already in your library. Nothing will change.", p)
            } else {
                line("\(preview.newCards.count) new \(preview.newCards.count == 1 ? "card" : "cards")", p)
                if !preview.identical.isEmpty { line("\(preview.identical.count) already in your library (unchanged)", p, muted: true) }
                if !preview.revisions.isEmpty {
                    Toggle(isOn: $applyRevisions) {
                        Text("Update \(preview.revisions.count) revised \(preview.revisions.count == 1 ? "card" : "cards")")
                            .font(Typeface.body).foregroundStyle(p.body)
                    }
                    .tint(p.secondary).padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
                }
                if !preview.conflicts.isEmpty {
                    line("\(preview.conflicts.count) conflicting \(preview.conflicts.count == 1 ? "card" : "cards") will be skipped", p, muted: true)
                }
                Text("Your reading history and bookmarks are never changed by adding a pack.")
                    .font(Typeface.label).foregroundStyle(p.secondary).padding(.top, 14)
            }
            Spacer()
            HStack {
                Button("Cancel") { model.cancelImport() }
                Spacer()
                Button(preview.alreadyInstalled ? "Done" : "Add to library") {
                    model.confirmImport(applyRevisions: applyRevisions)
                }
                .fontWeight(.semibold)
            }
            .font(Typeface.body).foregroundStyle(p.headline).buttonStyle(.plain)
            .padding(.bottom, 24).frame(minHeight: 44)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.background.ignoresSafeArea())
    }

    private func line(_ s: String, _ p: Palette, muted: Bool = false) -> some View {
        Text(s).font(Typeface.body).foregroundStyle(muted ? p.secondary : p.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
    }
}

// ==== LEGO END: 17 Import Preview (Counts, Consent, Result) ====
