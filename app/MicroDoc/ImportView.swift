//  ImportView.swift — what a pack will add, shown before anything changes.
//  Explicit confirmation; revisions only with consent; conflicts never applied.

import SwiftUI

// ==== LEGO START: 17 Import Preview (Counts, Consent, Result) ====

struct ImportView: View {
    let preview: ImportPreview
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @State private var applyRevisions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The details scroll when they can't all fit (the largest text sizes); the
            // two buttons stay at the bottom, always reachable.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(preview.alreadyInstalled ? "IN YOUR LIBRARY" : "NEW PACK").smallCaps(p).padding(.top, 24)
                    Text(preview.manifest.title).pageTitle(p)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6).padding(.bottom, 16)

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
                            .underline(p)
                        }
                        if !preview.conflicts.isEmpty {
                            line("\(preview.conflicts.count) conflicting \(preview.conflicts.count == 1 ? "card" : "cards") will be skipped", p, muted: true)
                        }
                        Text("Your reading history and bookmarks are never changed by adding a pack.")
                            .smallNote(p).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                    }
                }
                .pageColumn().padding(.horizontal, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            FitBar {
                // Nothing to call off when nothing will change: Done alone.
                if !preview.alreadyInstalled { Button("Cancel") { model.cancelImport() }.buttonStyle(RoomyButton()) }
            } trailing: {
                Button(preview.alreadyInstalled ? "Done" : "Add to library") {
                    if preview.alreadyInstalled { model.cancelImport() } else { model.confirmImport(applyRevisions: applyRevisions) }
                }
                .fontWeight(.semibold).buttonStyle(RoomyButton())
            }
            .font(Typeface.body).foregroundStyle(p.headline).buttonStyle(.plain)
            .pageColumn().padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.background.ignoresSafeArea())
    }

    private func line(_ s: String, _ p: Palette, muted: Bool = false) -> some View {
        Text(s).font(Typeface.body).foregroundStyle(muted ? p.secondary : p.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .underline(p)
    }
}

// ==== LEGO END: 17 Import Preview (Counts, Consent, Result) ====
