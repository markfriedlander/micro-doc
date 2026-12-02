//  GuideView.swift — "How Micro Doc works": renders the bundled Guide.md, which is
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(Guide.markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    row(line, p)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .background(p.background.ignoresSafeArea())
    }

    @ViewBuilder
    private func row(_ line: String, _ p: Palette) -> some View {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("# ") {
            Text(String(t.dropFirst(2))).font(Typeface.endTitle).foregroundStyle(p.headline).padding(.bottom, 4)
        } else if t.hasPrefix("## ") {
            Text(String(t.dropFirst(3)).uppercased()).font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
                .padding(.top, 18)
        } else if t.hasPrefix("- ") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("·").foregroundStyle(p.secondary)
                Text(CardView.markdown(String(t.dropFirst(2)))).foregroundStyle(p.body)
            }.font(Typeface.body)
        } else if let r = t.range(of: #"^\d+\. "#, options: .regularExpression) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(t[r]).trimmingCharacters(in: .whitespaces)).foregroundStyle(p.secondary)
                Text(CardView.markdown(String(t[r.upperBound...]))).foregroundStyle(p.body)
            }.font(Typeface.body)
        } else if !t.isEmpty {
            Text(CardView.markdown(t)).font(Typeface.body).foregroundStyle(p.body)
        }
    }
}

// ==== LEGO END: 19 Guide (Bundled Guide.md, Simple Renderer) ====
