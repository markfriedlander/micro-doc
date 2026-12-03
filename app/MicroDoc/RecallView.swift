//  RecallView.swift — "What do you remember?". Now and then a subject you finished
//  comes back as just its drawing and title. Think it over; tap to lift the veil and
//  the whole subject is there again (cover and story). No score, no right or wrong:
//  the recall itself is what makes it stick (docs/research/MEMORY_BRIEF.md).

import SwiftUI

// ==== LEGO START: 21 What Do You Remember (Returning Subjects) ====

struct RecallView: View {
    let card: Card
    let safeArea: EdgeInsets
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if model.revealedRecalls.contains(card.id) {
            CardView(card: card, safeArea: safeArea)
        } else {
            veil
        }
    }

    private var veil: some View {
        let p = Palette.of(scheme)
        return GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("WHAT DO YOU REMEMBER?")
                    Spacer()
                    Text(card.category.uppercased())
                }
                .font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
                .lineLimit(1)
                .frame(minHeight: 28)
                Spacer(minLength: PageMetrics.airMin)
                cue(p)
                    .frame(maxWidth: .infinity)
                    .frame(height: min(geo.size.width * 0.75, (geo.size.height - safeArea.top - safeArea.bottom) * 0.34))
                Text(card.subject.title)
                    .font(Typeface.headline).foregroundStyle(p.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 28)
                Text("Think it over, then tap to see it again.")
                    .font(Typeface.closing).foregroundStyle(p.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                Spacer(minLength: PageMetrics.airMin)
                VStack(spacing: 10) {
                    Rectangle().fill(p.hairline).frame(height: 1)
                    HStack {
                        Text("MICRODOC / \(card.number)")
                        Spacer()
                        Text("TAP TO SEE")
                    }
                    .font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
                    .frame(minHeight: 32)
                }
            }
            .padding(.horizontal, PageMetrics.hPad)
            .padding(.top, safeArea.top + PageMetrics.topPad)
            .padding(.bottom, safeArea.bottom + PageMetrics.bottomPad)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeInOut(duration: 0.35)) { model.revealRecall(card) } }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the subject again")
            .accessibilityAddTraits(.isButton)
        }
        .background(p.background)
    }

    /// The recall cue: the house drawing (made to carry the subject's central idea),
    /// or the picture when there is no drawing.
    @ViewBuilder private func cue(_ p: Palette) -> some View {
        if let d = card.drawing, let ui = Library.image(named: d.file) {
            Image(uiImage: ui).renderingMode(.template).resizable().scaledToFit()
                .foregroundStyle(p.headline)
                .accessibilityLabel(d.description ?? "Drawing")
        } else {
            CardImage(card: card, palette: p)
        }
    }
}

// ==== LEGO END: 21 What Do You Remember (Returning Subjects) ====
