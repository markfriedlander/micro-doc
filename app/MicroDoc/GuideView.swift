//  GuideView.swift — "How MicroDoc works": renders the bundled Guide.md, which is
//  also the team's reference for how the app behaves. Any user-visible change must
//  update Guide.md in the same change (see CLAUDE.md).

import SwiftUI

// ==== LEGO START: 19 Guide (Bundled Guide.md, Simple Renderer) ====

enum Guide {
    static var markdown: String {
        guard let url = Bundle.main.url(forResource: "Guide", withExtension: "md"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "# Guide\n\nThe guide is missing from this build." }
        return s
    }
}

struct GuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(Guide.markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    row(line, p)
                }
            }
            .pageColumn()
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .background(p.background.ignoresSafeArea())
        .softTop(p)
    }

    @ViewBuilder
    private func row(_ line: String, _ p: Palette) -> some View {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("# ") {
            Text(String(t.dropFirst(2))).pageTitle(p).padding(.bottom, 4)
            Button("Show me the swipes again \u{203A}") { model.showWelcome() }
                .buttonStyle(.plain).font(Typeface.body).foregroundStyle(p.headline)
                .hitTarget().accessibilityLabel("Show me the swipes again")
                .padding(.bottom, 8)
        } else if t.hasPrefix("## ") {
            Text(String(t.dropFirst(3)).uppercased()).smallCaps(p)
                .accessibilityLabel(String(t.dropFirst(3))).accessibilityAddTraits(.isHeader)
                .padding(.top, 18)
        } else if t.hasPrefix("- ") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("•").foregroundStyle(p.secondary).accessibilityHidden(true)
                Text(InlineMarkdown.attributed(String(t.dropFirst(2)))).foregroundStyle(p.body)
            }.font(Typeface.body)
        } else if let r = t.range(of: #"^\d+\. "#, options: .regularExpression) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(t[r]).trimmingCharacters(in: .whitespaces)).foregroundStyle(p.secondary)
                Text(InlineMarkdown.attributed(String(t[r.upperBound...]))).foregroundStyle(p.body)
            }.font(Typeface.body)
        } else if !t.isEmpty {
            Text(InlineMarkdown.attributed(t)).font(Typeface.body).foregroundStyle(p.body)
        }
    }
}

// ==== LEGO END: 19 Guide (Bundled Guide.md, Simple Renderer) ====
