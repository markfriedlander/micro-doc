//  WatchPhone.swift — the Watch's half of the line to the phone.

import WatchConnectivity

// ==== LEGO START: 58 Watch Phone (Sends Your Marks, Hears the Phone's, Takes In Your Packs) ====

@MainActor
final class WatchPhone: NSObject, WCSessionDelegate {
    static let shared = WatchPhone()

    func start() { WCSession.default.delegate = self; WCSession.default.activate() }

    /// All the phone hasn't confirmed, in one letter; an older one still on its way is taken back.
    func send() {
        let s = WCSession.default
        guard s.activationState == .activated, let letter = WatchLibrary.shared.marks.letter, let d = try? JSONEncoder().encode(letter) else { return }
        s.outstandingUserInfoTransfers.forEach { $0.cancel() }
        s.transferUserInfo(["marks": d])
    }

    /// Which packs are here, so that the phone sends them if they aren't the ones it has.
    private func sayPacks() {
        let have = (try? WatchLibrary.addedFile.checkResourceIsReachable()) == true ? UserDefaults.standard.string(forKey: "packs") : nil
        try? WCSession.default.updateApplicationContext(["packs": have ?? ""])
    }

    private func heard(_ d: Data?) {
        if let d, let a = try? JSONDecoder().decode(WatchMarks.Answer.self, from: d) { WatchLibrary.shared.hear(a) }
    }

    nonisolated func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let d = s.receivedApplicationContext["read"] as? Data
        Task { @MainActor in
            self.heard(d); self.send()
            try? await Task.sleep(for: .seconds(3))     // packs that came while MicroDoc was closed are handed over first
            self.sayPacks()
        }
    }
    nonisolated func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) {
        let d = c["read"] as? Data
        Task { @MainActor in self.heard(d) }
    }
    /// Your packs. The file is gone once this returns, so it is put away here.
    nonisolated func session(_ s: WCSession, didReceive file: WCSessionFile) {
        guard let sha = file.metadata?["packs"] as? String, let d = try? Data(contentsOf: file.fileURL), (try? JSONDecoder().decode([WatchCard].self, from: d)) != nil else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        guard (try? d.write(to: WatchLibrary.addedFile, options: .atomic)) != nil else { return }
        UserDefaults.standard.set(sha, forKey: "packs")
        Task { @MainActor in WatchLibrary.shared.packsArrived(); self.sayPacks() }
    }
}

// ==== LEGO END: 58 Watch Phone (Sends Your Marks, Hears the Phone's, Takes In Your Packs) ====
