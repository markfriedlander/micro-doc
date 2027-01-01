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

    var body: some View {
        if model.revealedRecalls.contains(card.id) {
            CardView(card: card, safeArea: safeArea)
        } else {
            veil
        }
    }

    private var veil: some View {
        GeometryReader { geo in
            PageFrame(safeArea: safeArea) {
                FitBar { Text("WHAT DO YOU REMEMBER?") } trailing: { Text(card.category.uppercased()) }
                    .frame(minHeight: PageMetrics.headerMin)
            } middle: {
                Spacer(minLength: PageMetrics.airMin)
                // The recall cue: the house drawing (made to carry the subject's central
                // idea), or the picture when there is no drawing.
                CardImage(card: card, preferDrawing: true)
                    .frame(maxWidth: .infinity)
                    .frame(height: min(geo.size.width * 0.75, (geo.size.height - safeArea.top - safeArea.bottom) * (type.isAccessibilitySize ? 0.22 : 0.34)))
                Text(card.subject.title)
                    .font(Typeface.headline).foregroundStyle(p.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 28)
                Text("Think it over, then tap to see it again.")
                    .font(Typeface.closing).foregroundStyle(p.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                Spacer(minLength: PageMetrics.airMin)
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
}

// ==== LEGO END: 21 What Do You Remember (Returning Subjects) ====
