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
    @Environment(\.palette) private var p
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.fold) private var fold

    var body: some View {
        if model.revealedRecalls.contains(card.id) {
            CardView(card: card, safeArea: safeArea)
        } else {
            veil
        }
    }

    private var veil: some View {
        GeometryReader { geo in
            let m = PageMetrics.of(geo.size, safeArea, type, legibility, fold: fold)
            PageFrame(safeArea: safeArea) {
                FitBar { Text("WHAT DO YOU REMEMBER?") } trailing: { Text(card.category.uppercased()) }
                    .frame(minHeight: PageMetrics.headerMin)
            } middle: {
                // The recall cue: the house drawing (made to carry the subject's central
                // idea), or the picture when there is no drawing.
                if m.isWide {
                    SeeAndRead(metrics: m) { CardImage(card: card, preferDrawing: true) } read: { cue(m, .leading) }
                } else {
                    Spacer(minLength: PageMetrics.airMin)
                    CardImage(card: card, preferDrawing: true)
                        .frame(maxWidth: .infinity)
                        .frame(height: m.pictureHeight(share: type.isAccessibilitySize ? 0.22 : 0.34))
                        .padding(.bottom, 28)
                    cue(m, .center)
                    Spacer(minLength: PageMetrics.airMin)
                }
            } footer: {
                FitBar { Text("MICRODOC / \(card.number)") } trailing: { Text("TAP TO SEE") }
                    .frame(minHeight: PageMetrics.footerMin)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { Motion.fade(0.35) { model.revealRecall(card) } }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the subject again")
            .accessibilityAddTraits(.isButton).accessibilityInputLabels(["Tap to see"])
        }
        .background(p.background)
    }

    @ViewBuilder private func cue(_ m: PageMetrics, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 14) {
            Text(card.subject.title).font(m.headlineFont).foregroundStyle(p.headline)
            Text("Think it over, then tap to see it again.").font(Typeface.closing).foregroundStyle(p.secondary)
        }
        .multilineTextAlignment(side == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: side == .center ? .center : .leading)
    }
}

// ==== LEGO END: 21 What Do You Remember (Returning Subjects) ====
