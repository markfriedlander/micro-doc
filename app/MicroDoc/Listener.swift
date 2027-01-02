//  Listener.swift — MicroDoc reads to you (Mark, 2027-01-01): the pages turn by themselves, and it goes on to the
//  next subject until you stop it. The one thing here that goes on by itself, and only because you asked. Your own
//  swipes and keys lead; the voice follows.
//  The page looks as always. The spoken sentence was lit at first, but Siri's voice tells too late where it is, and
//  handed one sentence at a time it sounded clipped: the sound matters more (Mark, by ear, the same day).

import AVFoundation
import MediaPlayer
import SwiftUI

// ==== LEGO START: 49 Listener (What Is Said, Where It Is, Pages That Follow) ====

@Observable @MainActor
final class Listener: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Listener()

    /// One sentence: its page (two or more only for words too large for one), and where in its paragraph it begins.
    private struct Line { let text: String, pages: [(page: Int, at: Int)], pause: TimeInterval, paragraph: Int, at: Int }
    /// What the voice is handed at once: the rest of a paragraph on a page, so that it flows from sentence to sentence.
    private struct Breath { let first: Int, last: Int, from: Int, pause: TimeInterval, speed: Double, utterance: AVSpeechUtterance }

    private(set) var isPlaying = false
    /// "All About Eve", before the line that only hints at it. Off to begin with: on the couch it spoils the hook.
    var saysName = UserDefaults.standard.bool(forKey: "listenSaysName") { didSet { UserDefaults.standard.set(saysName, forKey: "listenSaysName") } }
    /// For bed: finishes the subject it is on after 30 minutes, then stops, and is off again.
    var stopsLater = false { didSet { stopAt = stopsLater && isPlaying ? Date() + Self.bedtime : nil; keepAwake() } }
    static let bedtime: TimeInterval = 30 * 60
    /// Nothing heard on the way to sleep counts as read, or you'd be asked what you remember of it.
    var withholdsMarks: Bool { isPlaying && stopsLater }
    /// Reading to someone with VoiceOver on: the pages are hidden from it (each page says so itself, or its own
    /// "I'm the one on screen" would win) and ListeningRest stands in for them.
    var isResting: Bool { isPlaying && voiceOver }
    private var voiceOver = UIAccessibility.isVoiceOverRunning

    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored private var synth = AVSpeechSynthesizer()
    @ObservationIgnored private var place: (card: String, page: Int)?
    @ObservationIgnored private var lines: [Line] = []
    @ObservationIgnored private var paragraphs: [String] = []
    /// The sentence to speak from.
    @ObservationIgnored private var index = 0
    /// What is waiting to be spoken. Anything not in here is from before, and ignored.
    @ObservationIgnored private var queue: [ObjectIdentifier: Breath] = [:]
    /// What is being spoken, since when, and the turns of the page due while it is.
    @ObservationIgnored private var breath: (Breath, since: Date)?
    @ObservationIgnored private var turning: Task<Void, Never>?
    /// Letters a second at normal speed, learned from every paragraph (Siri's voice: about 19).
    @ObservationIgnored private var pace = 18.0
    @ObservationIgnored private var stopAt: Date?
    @ObservationIgnored private var recutAt = Date.distantPast
    /// When the first of what was just handed over is to be heard.
    @ObservationIgnored private var firstWords = Date.distantPast
    @ObservationIgnored private var starting: Task<Void, Never>?
    private enum Pause { case you, cover, call }
    @ObservationIgnored private var paused = Pause.you
    @ObservationIgnored private var readied = false

    private override init() { super.init(); synth.delegate = self }

    private func note(_ s: String) {
    }

    // MARK: Starting and stopping

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        guard !isPlaying, let model, model.welcomePage == nil, !model.isCovered else { return }
        Voice.shared.stop()
        isPlaying = true
        if stopsLater { stopAt = Date() + Self.bedtime }
        ready(); keepAwake()
        // VoiceOver is still saying which button you pressed.
        voiceOver = UIAccessibility.isVoiceOverRunning
        begin(after: voiceOver ? 1.2 : 0)
    }

    func pause() { pause(.you) }
    private func pause(_ why: Pause) {
        guard isPlaying else { return }
        note("pause \(why)")
        index = lineNow
        paused = why; isPlaying = false; stopAt = nil
        silence(); keepAwake(); nowPlaying()
    }

    private func silence() {
        starting?.cancel(); starting = nil
        upNext = nil
        hush()
    }

    /// A new synthesizer each time: stopped in the silence before a sentence, iOS 18's never spoke again (the XR, 2027-01-01).
    private func hush() {
        turning?.cancel(); turning = nil; breath = nil
        guard !queue.isEmpty else { return }
        queue = [:]
        synth.stopSpeaking(at: .immediate)
        synth = AVSpeechSynthesizer(); synth.delegate = self
    }

    /// My Canon or another page lies over the reader: the voice waits, and goes on when it is gone.
    func covered(_ now: Bool) {
        if now { pause(.cover) } else if !isPlaying, paused == .cover {
            paused = .you
            Task { try? await Task.sleep(for: .seconds(0.7)); play() }        // the jump you made there comes first
        }
    }

    /// The screen stays on while it reads to you, except on the way to sleep.
    private func keepAwake() { UIApplication.shared.isIdleTimerDisabled = isPlaying && !stopsLater }

    /// The new speed is heard as soon as the slider rests: the sentence begins again.
    func speedChanged() { if isPlaying { index = lineNow; begin(after: 0.4) } }

    // MARK: Where you are

    /// Speaks from the page on screen: from the sentence it stopped at, if that is where you still are.
    private func begin(after wait: TimeInterval) {
        silence()
        guard let model, case .subject(let c)? = model.currentItem else { return pause() }
        let n = model.currentSubPage, same = place?.card == c.id
        prepare(c)
        if !(same && lines.indices.contains(index) && lines[index].pages.contains { $0.page == n }) {
            index = lines.firstIndex { $0.pages.first?.page == n } ?? lines.firstIndex { $0.pages.contains { $0.page == n } } ?? 0
        }
        place = (c.id, n)
        nowPlaying()
        starting = Task {
            await Self.openSound()
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, isPlaying else { return }
            speak(from: index, pause: 0)
        }
    }

    /// You turned a page or went to another subject: the voice goes with you.
    func moved(forward: Bool = true) {
        guard isPlaying, let model else { return }
        guard let item = model.currentItem else { return pause() }                 // the end of the library
        let n = model.subPages[item.card.id] ?? 0
        if item.isRecall { Task { skip(forward ? 1 : -1) }; return }                // "What do you remember?" isn't read aloud
        if let place, place.card == item.card.id {
            if place.page == n { return }
            // The pages were cut anew (the phone was turned): keep to the sentence.
            if Date().timeIntervalSince(recutAt) < 1 { let to = place.page; Task { model.setSubPage(item.card.id, to) }; return }
        }
        note("you moved to \(item.card.id) page \(n)")
        begin(after: 0.4)
    }

    /// The same sentence again, on the page that holds it now.
    func pagesRecut() {
        guard isPlaying, upNext == nil, let model, let place, let c = model.currentCard, c.id == place.card else { return }
        index = lineNow
        prepare(c)
        recutAt = Date()
        if lines.indices.contains(index) { show(lines[index].pages[0].page) }
        begin(after: 0.4)
    }

    /// To the next (or the previous) subject, past any that has come back as a question.
    func skip(_ step: Int, pause gap: TimeInterval = 0) {
        guard let model else { return }
        var i = model.page + step
        while model.deck.indices.contains(i), model.deck[i].isRecall { i += step }
        guard model.deck.indices.contains(i) else { return pause() }
        let c = model.deck[i].card
        silence(); prepare(c); index = 0
        place = (c.id, 0)
        upNext = (i, c.id)
        if gap == 0 { arrive() }
        if isPlaying { speak(from: 0, pause: gap) }
        nowPlaying()
    }
    /// The subject to go to when its first words begin, so that the last thought has its silence.
    @ObservationIgnored private var upNext: (page: Int, card: String)?
    private func arrive() {
        guard let (i, id) = upNext, let model else { return }
        upNext = nil
        model.subPages[id] = nil
        Motion.animate { model.page = i }
    }

    private func show(_ page: Int) {
        guard let model, let id = place?.card else { return }
        place = (id, page)
        if model.subPages[id] ?? 0 != page { Motion.animate { model.setSubPage(id, page) } }
    }

    // MARK: What is said

    private func prepare(_ c: Card) {
        lines = []; paragraphs = []
        guard let model, let m = model.pageMetrics else { return }
        let pages = Paginator.pages(for: c, metrics: m, model: model)
        model.pageCounts[c.id] = pages.count        // with the screen locked nobody has drawn them yet
        if saysName { add([(0, Self.name(c))], pause: 0) }
        add([(0, InlineMarkdown.plain(c.headline))], pause: saysName ? 0.6 : 0)
        var i = 0
        while i < pages.count {
            let first = pages[i]
            let same = pages[i...].prefix { $0.kind == first.kind && $0.beatIndex == first.beatIndex }
            add(same.filter { !$0.text.isEmpty }.map { ($0.index, InlineMarkdown.plain($0.text)) }, pause: first.kind == .cover ? 0.4 : 0.6)
            if let closing = first.closing { add([(first.index, closing)], pause: 0.8) }
            i += same.count
        }
    }

    /// Words that belong together, over one page or more.
    private func add(_ parts: [(page: Int, words: String)], pause: TimeInterval) {
        var all = "", begins: [Int] = []
        for p in parts { if !all.isEmpty { all += " " }; begins.append(all.utf16.count); all += p.words }
        let sentences = Sentences.split(all)
        func place(_ i: String.Index) -> Int { all.utf16.distance(from: all.startIndex, to: i) }
        var start = all.startIndex
        for (k, r) in sentences.enumerated() {
            let fresh = k == 0 || all[sentences[k - 1].upperBound..<r.lowerBound].contains(where: \.isNewline)
            if fresh {
                start = r.lowerBound
                let end = zip(sentences[k...], sentences[(k + 1)...]).first { all[$0.upperBound..<$1.lowerBound].contains(where: \.isNewline) }?.0.upperBound
                paragraphs.append(String(all[start..<(end ?? sentences.last!.upperBound)]))
            }
            let on = zip(begins, parts).filter { b, p in b < place(r.upperBound) && b + p.words.utf16.count > place(r.lowerBound) }
            lines.append(Line(text: String(all[r]), pages: on.map { b, p in (p.page, max(b, place(r.lowerBound)) - place(start)) },
                              pause: k == 0 ? pause : fresh ? 0.3 : 0, paragraph: paragraphs.count - 1, at: place(r.lowerBound) - place(start)))
        }
    }

    /// "All About Eve (1950)" is said without the year.
    private static func name(_ c: Card) -> String {
        c.subject.title.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
    }

    private func speak(from i: Int, pause gap: TimeInterval) {
        hush()
        guard lines.indices.contains(i) else { return pause() }
        firstWords = Date() + gap
        var n = i
        while n < lines.count {
            let l = lines[n]
            let last = lines[n...].prefix { $0.paragraph == l.paragraph && $0.pages.first?.page == l.pages.first?.page }.indices.last!
            let to = lines[last].at + lines[last].text.utf16.count
            let u = Voice.shared.utterance(Self.cut(paragraphs[l.paragraph], l.at, to))
            u.preUtteranceDelay = n == i ? gap : l.pause
            queue[ObjectIdentifier(u)] = Breath(first: n, last: last, from: l.at, pause: u.preUtteranceDelay, speed: Voice.shared.speed, utterance: u)
            synth.speak(u)
            n = last + 1
        }
    }

    private static func cut(_ s: String, _ a: Int, _ b: Int) -> String {
        String(s[String.Index(utf16Offset: a, in: s)..<String.Index(utf16Offset: min(b, s.utf16.count), in: s)])
    }

    private func began(_ id: ObjectIdentifier) {
        guard isPlaying, let b = queue[id] else { return }
        // iOS 27 reports the start before the silence, iOS 18 after it: the last thought keeps its page until the silence is over.
        let wait = firstWords.timeIntervalSinceNow
        if upNext != nil, wait > 0.3 { Task { try? await Task.sleep(for: .seconds(wait)); began(id) }; return }
        var quiet = b.pause
        if upNext != nil { quiet = 0 } else if #unavailable(iOS 27) { quiet = 0 }
        arrive()
        index = b.first
        breath = (b, Date() + quiet)
        let first = lines[b.first]
        note("\(place?.card ?? "") line \(b.first)-\(b.last) page \(first.pages[0].page): \(first.text.prefix(50))")
        show(first.pages[0].page)
        // A sentence that runs on over the next page (enormous text): turn when it should be there.
        let turns = lines[b.last].pages.dropFirst()
        guard !turns.isEmpty else { return }
        turning = Task {
            for t in turns {
                let due = quiet + Self.length(Self.cut(paragraphs[first.paragraph], b.from, t.at)) / (pace * b.speed)
                try? await Task.sleep(for: .seconds(max(0, due + (breath?.since ?? Date()).timeIntervalSinceNow - quiet)))
                guard !Task.isCancelled, isPlaying, breath?.0.first == b.first else { return }
                note("  on to page \(t.page)")
                show(t.page)
            }
        }
    }

    private func ended(_ id: ObjectIdentifier) {
        guard isPlaying, let b = queue[id] else { return }
        queue[id] = nil; turning?.cancel()
        if let (now, since) = breath, now.first == b.first {
            let long = Self.length(b.utterance.speechString), took = Date().timeIntervalSince(since)
            if long > 60, took > 1 { pace = min(30, max(9, pace * 0.5 + 0.5 * long / took / b.speed)) }
        }
        guard b.last + 1 >= lines.count else { return }
        note("\(place?.card ?? "") ended")
        if let stopAt, Date() >= stopAt { pause(); stopsLater = false; index = 0; return }
        skip(1, pause: 2)
    }

    /// How long words take to say, in letters: a figure takes about as long as five (measured with Siri's voice, 2027-01-01).
    private static func length(_ s: String) -> Double { s.reduce(0) { $0 + ($1.isNumber ? 5 : 1) } }

    /// The sentence it is at. Reckoned, because Siri's voice reports its words late; a little early rather than late,
    /// so that after a pause you hear a sentence again and never miss one.
    private var lineNow: Int {
        guard let (b, since) = breath else { return index }
        var left = (Date().timeIntervalSince(since) - 0.7) * pace * b.speed
        for n in b.first..<b.last { left -= Self.length(lines[n].text); if left < 0 { return n } }
        return b.last
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u); Task { @MainActor in self.began(id) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u); Task { @MainActor in self.ended(id) }
    }

    // MARK: The lock screen, headphones, a phone call

    private nonisolated static func openSound() async {
        await Task.detached(priority: .userInitiated) {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try? AVAudioSession.sharedInstance().setActive(true)
        }.value
    }

    /// Once, the first time you listen.
    private func ready() {
        guard !readied else { return }
        readied = true
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor () -> Void) {
            command.isEnabled = true
            command.addTarget { _ in Task { @MainActor in act() }; return .success }
        }
        on(c.playCommand) { self.play() }
        on(c.pauseCommand) { self.pause() }
        on(c.togglePlayPauseCommand) { self.toggle() }
        on(c.nextTrackCommand) { self.skip(1) }
        // As in any player: back to its beginning first, and to the one before it from there.
        on(c.previousTrackCommand) { self.index > 2 ? self.skip(0) : self.skip(-1) }
        let n = NotificationCenter.default
        n.addObserver(forName: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Listener.shared.voiceOver = UIAccessibility.isVoiceOverRunning }
        }
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { x in
            let began = x.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
            let goOn = AVAudioSession.InterruptionOptions(rawValue: x.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            MainActor.assumeIsolated { Listener.shared.interrupted(began, goOn) }
        }
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { x in
            guard x.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { Listener.shared.pause() }        // the headphones came out
        }
    }

    func interrupted(_ began: Bool, _ goOn: Bool) {
        note("interruption \(began ? "began" : "ended, go on: \(goOn)")")
        if began { pause(.call) } else if goOn, !isPlaying, paused == .call { play() }
    }

    private func nowPlaying() {
        guard let model, let id = place?.card, let c = model.cards.first(where: { $0.id == id }) else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: c.subject.title, MPMediaItemPropertyArtist: "MicroDoc",
                                   MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0]
        if let image = Self.cover(c, model.pictureMode) { info[MPMediaItemPropertyArtwork] = Self.artwork(image) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }
    /// Apart, because the system asks for it from a thread of its own.
    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }

    /// The subject's picture on MicroDoc's own dark page, square.
    private static func cover(_ c: Card, _ mode: PictureMode) -> UIImage? {
        guard let source = CardImage.source(c, mode: mode) else { return nil }
        let side: CGFloat = 600, room = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 60, dy: 60), p = Palette.dark
        func fit(_ aspect: CGFloat) -> CGRect {
            let w = min(room.width, room.height * aspect), h = w / aspect
            return CGRect(x: room.midX - w / 2, y: room.midY - h / 2, width: w, height: h)
        }
        let drawing = Library.drawing(named: source.file), image = drawing == nil ? Library.image(named: source.file) : nil
        guard drawing != nil || image != nil else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { x in
            UIColor(p.background).setFill(); x.fill(CGRect(x: 0, y: 0, width: side, height: side))
            if let drawing { drawing.draw(in: x.cgContext, fit(drawing.aspect), ink: UIColor(p.headline).cgColor) }
            else if let image {
                (source.isDrawing ? image.withTintColor(UIColor(p.headline), renderingMode: .alwaysOriginal) : image).draw(in: fit(image.size.width / image.size.height))
            }
        }
    }

}

// ==== LEGO END: 49 Listener (What Is Said, Where It Is, Pages That Follow) ====

// ==== LEGO START: 50 Listening Controls (Listen/Pause, Speed, Name, Bedtime) ====

/// LISTEN or PAUSE, in the middle of the page's last line. Press and hold for the controls.
struct ListenButton: View {
    var alignment = Alignment.center
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @State private var held = false
    var body: some View {
        let on = Listener.shared.isPlaying
        Button { if held { held = false } else { Listener.shared.toggle() } } label: {
            ZStack(alignment: alignment) { Text("LISTEN").opacity(on ? 0 : 1); Text("PAUSE").opacity(on ? 1 : 0) }.fontWeight(.bold).foregroundStyle(p.headline)
        }
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in held = true; model.listeningControls = true })
        .hitTarget()
        .accessibilityLabel(on ? "Pause" : "Listen")
        .accessibilityInputLabels([on ? "Pause" : "Listen"])
        .accessibilityHint(on ? "" : "Reads to you from this page on")
        .accessibilityAction(named: "Listening controls") { model.listeningControls = true }
        .accessibilityShowsLargeContentViewer()
        .onChange(of: model.listeningControls) { _, open in if !open { held = false } }
    }
}

/// Speed, the name first, and the bedtime stop: in My Canon, and over the page after a press and hold.
struct ListeningControls: View {
    /// In My Canon the voice is waiting, so a few lines are spoken to judge by. Nil where it is reading.
    var sample: String?
    @Environment(\.palette) private var p
    @Bindable private var listener = Listener.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VoiceSliders(sample: sample)
            Toggle(isOn: $listener.saysName) { Text("Say the subject\u{2019}s name first").foregroundStyle(p.body) }
                .tint(p.secondary).padding(.vertical, 6)
            Toggle(isOn: $listener.stopsLater) { Text("Stop after 30 minutes").foregroundStyle(p.body) }
                .tint(p.secondary).padding(.vertical, 6)
            Text("For bed. It finishes the subject it\u{2019}s on, and nothing you hear until then is marked as read.").smallNote(p)
        }
        .font(Typeface.body)
    }
}

struct ListeningSheet: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("LISTENING").smallCaps(p).accessibilityLabel("Listening").accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("DONE") { dismiss() }.buttonStyle(.plain).smallCaps(p).hitTarget().accessibilityLabel("Done")
                }
                ListeningControls()
            }
            .padding(PageMetrics.hPad).pageColumn()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(p.background.ignoresSafeArea())
        .presentationDetents([.height(height), .large])
    }
}

/// With VoiceOver on, one quiet thing to rest on while MicroDoc reads: pages that turn under it aren't read out,
/// so the two voices never talk at once. Double-tap it to pause.
struct ListeningRest: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        content
            .overlay {
                if Listener.shared.isResting {
                    Color.clear.contentShape(Rectangle()).allowsHitTesting(false)
                        .accessibilityElement().accessibilityLabel("Pause").accessibilityAddTraits([.isButton, .startsMediaSession])
                        .accessibilityAction { Listener.shared.pause() }
                        .accessibilityAction(named: "Listening controls") { model.listeningControls = true }
                        .accessibilityAction(named: "Previous subject") { Listener.shared.skip(-1) }
                        .accessibilityAction(named: "Next subject") { Listener.shared.skip(1) }
                }
            }
            .accessibilityAction(.magicTap) { Listener.shared.toggle() }
    }
}

// ==== LEGO END: 50 Listening Controls (Listen/Pause, Speed, Name, Bedtime) ====
