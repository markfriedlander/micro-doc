//  WidgetShelf.swift — the few pictures the app sets out for the widget, and the link back.
//
//  A widget can't read the app's own storage. The app puts copies of drawings
//  from subjects you haven't read in a folder both can open (an App Group), with a
//  list; the widget only reads it. A tap sends microdoc://card/<ID> to the app.

import UIKit

// ==== LEGO START: 24 Widget Shelf (Shared Folder, Picture List, Card Link) ====

struct WidgetPicture: Codable, Hashable {
    let id: String, headline: String, file: String
    /// What the drawing shows, for VoiceOver.
    let description: String?
}

enum WidgetShelf {
    static let widgetKind = "PictureWidget"
    private static let group = "group.com.MarkFriedlander.MicroDoc"

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("WidgetShelf", isDirectory: true)
    }
    private static var listURL: URL? { folder?.appendingPathComponent("pictures.json") }
    static func imageURL(_ p: WidgetPicture) -> URL? { folder?.appendingPathComponent(p.file) }

    enum Art { case drawing(LineDrawing), picture(UIImage) }
    static func art(_ p: WidgetPicture) -> Art? {
        guard let url = imageURL(p) else { return nil }
        return url.pathExtension == "svg" ? LineDrawing(file: url).map(Art.drawing) : UIImage(contentsOfFile: url.path).map(Art.picture)
    }

    static func load() -> [WidgetPicture] {
        guard let url = listURL, let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WidgetPicture].self, from: d)) ?? []
    }
    static func save(_ pictures: [WidgetPicture]) throws {
        guard let url = listURL else { return }
        try JSONEncoder().encode(pictures).write(to: url, options: .atomic)
    }

    static func link(to cardID: String) -> URL { URL(string: "microdoc://card/\(cardID)")! }
    static func cardID(in url: URL) -> String? {
        url.scheme == "microdoc" && url.host() == "card" ? url.lastPathComponent : nil
    }
}

// ==== LEGO END: 24 Widget Shelf (Shared Folder, Picture List, Card Link) ====
