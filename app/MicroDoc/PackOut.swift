//  PackOut.swift — save a pack as a file, to keep or to give away, and take one out of the
//  library (owner, 2027-01-01).

import SwiftUI
import UIKit

// ==== LEGO START: 42 A Pack's File, and Removing a Pack ====

enum Device {
    /// "iPhone" or "iPad", for sentences about this one.
    static let isMac = ProcessInfo.processInfo.isiOSAppOnMac
    @MainActor static var name: String { isMac ? "Mac" : UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

/// The two rows on an added pack's page.
struct PackOut: View {
    let pack: InstalledPack
    let removed: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @State private var file: FileToKeep?
    @State private var asking = false
    @State private var trouble: String?

    struct FileToKeep: Identifiable { let url: URL; var id: URL { url } }

    private var atWork: Bool { model.asking[pack.packID.lowercased()] != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line("Save the pack\u{2019}s file…") { save() }
            line("Remove this pack…") { asking = true }.disabled(atWork)
            if atWork { Text("An AI is at work on this pack. It can be removed once that\u{2019}s done.").smallNote(p).padding(.top, 8) }
            if let trouble { Text(trouble).smallNote(p).padding(.top, 8) }
        }
        .padding(.bottom, 12)
        .sheet(item: $file) { f in ShareSheet(url: f.url).presentationDetents([.medium, .large]).ignoresSafeArea() }
        .alert("Remove \u{201C}\(pack.title)\u{201D}?", isPresented: $asking) {
            Button("Save the file first…") { save() }
            Button("Remove the pack", role: .destructive) { model.remove(pack); removed() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let n = pack.cardIDs.count
            Text("Its \(n) \(n == 1 ? "card leaves" : "cards leave") this \(Device.name)\(CloudCopy.shared.isOn ? ", and your other devices that use iCloud" : ""). Your reading history stays.\n\nIf you may want them back, save the pack\u{2019}s file first.")
        }
    }

    private func save() {
        do { file = FileToKeep(url: try PackStore.fileToKeep(pack, credits: model.credits(pack))); trouble = nil }
        catch { trouble = "The file couldn\u{2019}t be made. \(error.localizedDescription)" }
    }

    private func line(_ s: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack { Text(s); Spacer() }.font(Typeface.body).foregroundStyle(p.body)
                .padding(.vertical, 12).underline(p).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Apple's own sheet: save to Files, send by AirDrop or Messages.
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

// ==== LEGO END: 42 A Pack's File, and Removing a Pack ====
