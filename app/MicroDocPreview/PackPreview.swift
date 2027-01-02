//  PackPreview.swift — what you see when you tap a pack in Messages, Mail or Files.
//  iOS shows this page, not the app; it can't hold a button that opens MicroDoc, so it says how.

import QuickLook
import SwiftUI

// ==== LEGO START: 45 A Pack's Preview (Title, One Drawing, How to Add It) ====

final class PackPreviewController: UIViewController, QLPreviewingController {
    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        let host = UIHostingController(rootView: PackPreview(pack: try? PackAtAGlance(url)))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        handler(nil)
    }
}

/// Just enough of a pack to recognise it. The app checks everything when it is added.
struct PackAtAGlance {
    enum Art { case drawing(LineDrawing), picture(UIImage) }      // a picture: from an older pack
    let title: String, count: Int
    private(set) var art: Art?, artSays = ""

    private struct Cards: Decodable {
        struct One: Decodable { let drawing: Drawing? }
        struct Drawing: Decodable { let file: String?, description: String? }
        let cards: [One]
    }

    init(_ url: URL) throws {
        let zip = try StoredZip(url: url)
        guard let m = zip.bytes("manifest.json"), let c = zip.bytes("cards.json") else { throw PackError.missing("the list of cards") }
        title = try JSONDecoder().decode(PackManifest.self, from: m).title
        let cards = try JSONDecoder().decode(Cards.self, from: c).cards
        count = cards.count
        for d in cards.compactMap(\.drawing) {
            guard let file = d.file, let data = zip.bytes("assets/" + file) else { continue }
            art = file.hasSuffix(".svg") ? LineDrawing(String(decoding: data, as: UTF8.self)).map(Art.drawing) : UIImage(data: data).map(Art.picture)
            if art != nil { artSays = d.description ?? "A drawing from this pack"; break }
        }
    }
}

struct PackPreview: View {
    let pack: PackAtAGlance?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var p: Palette { .of(scheme, contrast) }

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let pack {
                        Text("MICRODOC PACK").font(Typeface.label).tracking(Typeface.labelTracking).foregroundStyle(p.secondary)
                        Text(pack.title).font(Typeface.headline).foregroundStyle(p.headline)
                            .accessibilityAddTraits(.isHeader).padding(.top, 6)
                        drawing(pack).frame(maxWidth: .infinity, maxHeight: g.size.height * 0.4).padding(.vertical, 28)
                        Text("\(pack.count) \(pack.count == 1 ? "card" : "cards")").font(Typeface.body).foregroundStyle(p.body)
                        Text("To add it, tap Share, then MicroDoc.").font(Typeface.body).foregroundStyle(p.body).padding(.top, 8)
                    } else {
                        Text("This pack can\u{2019}t be read. The file may be damaged.").font(Typeface.body).foregroundStyle(p.body)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(p.background.ignoresSafeArea())
    }

    @ViewBuilder private func drawing(_ pack: PackAtAGlance) -> some View {
        switch pack.art {
        case .drawing(let d): DrawingView(drawing: d, ink: p.headline).accessibilityLabel(pack.artSays)
        case .picture(let i): Image(uiImage: i).renderingMode(.template).resizable().scaledToFit().foregroundStyle(p.headline).accessibilityLabel(pack.artSays)
        case nil: EmptyView()
        }
    }
}

// ==== LEGO END: 45 A Pack's Preview (Title, One Drawing, How to Add It) ====
