//  LinksView.swift — where Sources leads. On top, one button per thing to do (Read, Watch, Listen, See); then a little
//  further reading; then, folded away, every source the card was checked against,
//  for transparency. A card from a pack you added also says who wrote and checked it.

import SwiftUI

// ==== LEGO START: 22 Sources & Links (Read, Watch, Listen, See) ====

struct LinksView: View {
    let card: Card
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var showAll = false
    @State private var standing: String?      // who wrote and checked it, for a card from an added pack

    static let verbs: [(kind: String, verb: String)] = [("read", "Read"), ("watch", "Watch"), ("listen", "Listen"), ("see", "See")]

    var body: some View {
        let links = card.readerLinks
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(card.subject.title).pageTitle(p)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                // One button per thing to do, each opening its first link.
                let kinds = Self.verbs.filter { k in links.contains { $0.kind == k.kind } }
                HStack(spacing: 10) {
                    ForEach(kinds, id: \.kind) { k in
                        Button { open(links.first { $0.kind == k.kind }!) } label: {
                            Text(k.verb.uppercased())
                                .font(Typeface.label).tracking(1.5).foregroundStyle(p.headline)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 22)

                // Every hand-picked link, described.
                Text("FURTHER").smallCaps(p).accessibilityLabel("Further").accessibilityAddTraits(.isHeader).padding(.top, 30)
                ForEach(Array(links.enumerated()), id: \.offset) { _, l in
                    Button { open(l) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(Self.verbs.first { $0.kind == l.kind }?.verb ?? "Open") · \(Self.host(l.url))")
                                .smallCaps(p, tracking: 0.5)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(l.title ?? Self.host(l.url)).font(Typeface.body).foregroundStyle(p.body)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                        .underline(p)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // The whole record the card was checked against, folded away.
                Button { Motion.animate { showAll.toggle() } } label: {
                    HStack {
                        Text("All sources checked (\(Self.distinctSources(card).count))")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Text(showAll ? "Hide" : "Show")
                    }
                    .smallCaps(p, tracking: 0.5)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 18)
                if showAll {
                    ForEach(Array(Self.distinctSources(card).enumerated()), id: \.offset) { _, s in
                        Button { open(Card.Link(kind: "read", title: s.title, url: s.url)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title ?? Self.host(s.url)).font(Typeface.label).foregroundStyle(p.body)
                                    .multilineTextAlignment(.leading)
                                Text(Self.host(s.url)).smallNote(p)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let standing {
                    Text(standing).smallNote(p).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                }
                Text("Further reading is chosen for you. The full list is every page the card's facts were checked against.")
                    .smallNote(p)
                    .padding(.top, 18).padding(.bottom, 30)
            }
            .pageColumn().padding(.horizontal, 24)
        }
        .softTop(p, reach: 8)
        // The top row stays where it is; the words fade out under it.
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Text("SOURCES").smallCaps(p)
                Spacer()
                Button("Done") { dismiss() }.smallCaps(p).textCase(.uppercase).buttonStyle(RoomyButton())
                    .padding(.vertical, -13)        // room for a finger without a taller row
            }
            .pageColumn().padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 6)
        }
        .background(p.background.ignoresSafeArea())
        .onAppear { standing = model.standing(ofCard: card.id) }
    }

    /// The link opens once this sheet has finished closing (ReaderView's onDismiss),
    /// not after a guessed delay.
    private func open(_ l: Card.Link) {
        model.pendingLink = l
        dismiss()
    }

    static func host(_ url: String) -> String {
        (URL(string: url)?.host ?? url).replacingOccurrences(of: "www.", with: "")
    }

    /// One entry per page (cards often quote the same page several times).
    static func distinctSources(_ c: Card) -> [Card.Source] {
        var seen = Set<String>()
        return c.sources.filter { seen.insert($0.url).inserted }
    }
}

// ==== LEGO END: 22 Sources & Links (Read, Watch, Listen, See) ====
