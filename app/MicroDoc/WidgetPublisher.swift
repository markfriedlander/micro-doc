//  WidgetPublisher.swift — sets out pictures for the widget (Shared/WidgetShelf.swift).

import UIKit
import WidgetKit

// ==== LEGO START: 25 Widget Publisher (Which Pictures, Small Copies) ====

enum WidgetPublisher {
    /// Enough for more than a week of hourly pictures without opening the app.
    private static let shelfSize = 200
    /// Drawings go as they are, and the widget draws them. A picture from an older pack goes as
    /// a small copy: a widget has little memory, and shows at most about 360 points.
    private static let pixelWidth: CGFloat = 640

    /// Keeps the pictures still unread where they are and fills the gaps with others you
    /// haven't read. When everything is read, any subject may come up.
    @MainActor
    static func publish(cards: [Card], isRead: (String) -> Bool) {
        var pool: [String: (picture: WidgetPicture, source: URL)] = [:]
        let unread = cards.filter { !isRead($0.id) }
        for c in unread.isEmpty ? cards : unread {
            guard let art = c.drawnPicture, let source = PackStore.imageURLs[art.file] else { continue }
            // The revision is part of the name, so a redrawn picture replaces the old copy.
            pool[c.id] = (WidgetPicture(id: c.id, headline: c.headline, file: "\(c.id)-r\(c.revision ?? 1).\(source.pathExtension == "svg" ? "svg" : "png")",
                                        description: art.description), source)
        }
        let staying = WidgetShelf.load().map(\.id).filter { pool[$0] != nil }.prefix(shelfSize)
        let others = Set(pool.keys).subtracting(staying).shuffled().prefix(shelfSize - staying.count)
        let chosen = (staying + others).compactMap { pool[$0] }

        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        task = app.beginBackgroundTask { app.endBackgroundTask(task); task = .invalid }
        Task.detached(priority: .utility) {
            write(chosen)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetShelf.widgetKind)
            await MainActor.run { if task != .invalid { app.endBackgroundTask(task); task = .invalid } }
        }
    }

    private static func write(_ chosen: [(picture: WidgetPicture, source: URL)]) {
        guard let folder = WidgetShelf.folder else { NSLog("MicroDoc: no shared folder for the widget"); return }
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var ready: [WidgetPicture] = []
        for (picture, source) in chosen {
            guard let to = WidgetShelf.imageURL(picture) else { continue }
            // A drawing is a few hundred bytes: always the current one. A PNG is made once.
            let drawing = source.pathExtension == "svg"
            if drawing || !fm.fileExists(atPath: to.path) {
                guard let small = drawing ? try? Data(contentsOf: source) : smallCopy(of: source), (try? small.write(to: to, options: .atomic)) != nil else { continue }
            }
            ready.append(picture)
        }
        do { try WidgetShelf.save(ready) } catch { NSLog("MicroDoc: widget list not saved — %@", error.localizedDescription); return }
        let keep = Set(ready.map(\.file) + ["pictures.json"])
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where !keep.contains(name) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func smallCopy(of source: URL) -> Data? {
        guard let image = UIImage(contentsOfFile: source.path), image.size.width > 0 else { return nil }
        let size = CGSize(width: pixelWidth, height: pixelWidth * image.size.height / image.size.width)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

extension Card {
    /// The subject's drawing: its own, or a cover that is itself a drawing.
    var drawnPicture: (file: String, description: String?)? {
        if let d = drawing { return (d.file, d.description) }
        if let f = image.file, image.render == "template" { return (f, image.description) }
        return nil
    }
}

// ==== LEGO END: 25 Widget Publisher (Which Pictures, Small Copies) ====
