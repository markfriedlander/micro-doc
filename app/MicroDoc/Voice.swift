//  Voice.swift — MicroDoc reading aloud: the voice and its speed (Mark, 2027-01-01).
//  No voice is ever named: then iOS speaks with the one the device is set to, which can be a better
//  one than any an app may choose (Siri's, on Mark's iPhone 18). Siri's voice ignores an app's pitch, so there
//  is no pitch slider. What is known about Apple's voices, and how: docs/APPLE_VOICES.md.

import AVFoundation
import SwiftUI

// ==== LEGO START: 47 Voice (Speed, Hearing a Few Lines) ====

@Observable @MainActor
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Voice()
    /// How many times as fast as normal it really speaks. Slower than 0.7 isn't to be had.
    static let range = 0.7...2.0
    /// Kept on this device only.
    var speed = Voice.kept("voiceSpeed") { didSet { UserDefaults.standard.set(speed, forKey: "voiceSpeed"); Listener.shared.speedChanged() } }
    private(set) var isSpeaking = false
    /// How long the last words took, in seconds: for finding out what a speed really does.
    private(set) var took = 0.0
    /// How many words the voice reported: the best voices report few (Posey, 2026-07), so this tells them apart.
    private(set) var reports = 0
    /// The last sentence of what is being spoken. Only their own end counts: asking the synthesizer whether it still speaks, just as it
    /// ends, can answer yes, and the button stayed on "Stop" (Mark, 2027-01-01).
    @ObservationIgnored private var current: ObjectIdentifier?
    @ObservationIgnored private var opening: ObjectIdentifier?
    @ObservationIgnored private var began = Date.now
    @ObservationIgnored private let synth = AVSpeechSynthesizer()

    private static func kept(_ key: String) -> Double {
        let v = UserDefaults.standard.double(forKey: key)
        return range.contains(v) ? v : 1
    }

    private override init() { super.init(); synth.delegate = self }

    /// Apple's rate is no measure of speed: 1.5 times its normal rate spoke 2.4 times as fast, 0.6 times only a sixth slower.
    /// These two slopes fit Siri's voice and the plain one within a few hundredths (measured 2027-01-01, docs/APPLE_VOICES.md).
    private static func rate(for speed: Double) -> Float {
        AVSpeechUtteranceDefaultSpeechRate * Float(1 + (speed - 1) * (speed > 1 ? 0.35 : 2.35))
    }

    /// With VoiceOver on, the person's own voice and speed. Without it, iOS 27 speaks in Siri's voice and keeps to our speed
    /// (Mark's iPhone 18), but iOS 18 ignores our speed (the XR), so there it is asked for only with VoiceOver.
    private static var followsDevice: Bool {
        if #available(iOS 27, *) { return true }
        return UIAccessibility.isVoiceOverRunning
    }

    /// `leave`, for the test: speed or the assistive setting untouched, for these words only.
    func utterance(_ words: String, leave: Set<String> = []) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: words)
        if !leave.contains("speed") { u.rate = Self.rate(for: speed) }
        u.prefersAssistiveTechnologySettings = Self.followsDevice && !leave.contains("assist")
        return u
    }

    func say(_ words: String, leave: Set<String> = []) {
        // One utterance a sentence: the end of each is always reported, whatever the voice says about its words.
        let plain = String(InlineMarkdown.attributed(words).characters)
        let all = Sentences.split(plain).map { utterance(String(plain[$0]), leave: leave) }
        guard let first = all.first, let last = all.last else { return stop() }
        opening = ObjectIdentifier(first); current = ObjectIdentifier(last); isSpeaking = true; took = 0; reports = 0; began = .now
        synth.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        all.forEach(synth.speak)
    }

    /// Ends at once by itself: iOS 18 doesn't report the end of sentences still waiting their turn (the XR, 2027-01-01).
    func stop() {
        synth.stopSpeaking(at: .immediate)
        if current != nil { finish() }
    }

    private func finish() {
        took = Date.now.timeIntervalSince(began); isSpeaking = false; current = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in if id == self.opening { self.began = .now } }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in self.reports += 1 }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { ended(ObjectIdentifier(u)) }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { ended(ObjectIdentifier(u)) }
    private nonisolated func ended(_ id: ObjectIdentifier) {
        Task { @MainActor in
            guard id == self.current else { return }      // new words already began
            self.finish()
        }
    }
}

/// My Canon → Listening. Let go of a slider and you hear it, on the subject you are on.
struct VoiceSliders: View {
    /// Spoken when you let go; nil while MicroDoc is reading, which tells you itself.
    let sample: String?
    @Environment(\.palette) private var p
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Bindable private var voice = Voice.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VoiceSlider(title: "Speed", value: $voice.speed) { if let sample { voice.say(sample) } }
            .disabled(voiceOver).opacity(voiceOver ? 0.5 : 1)
            if voiceOver {
                Text("While VoiceOver is on, MicroDoc speaks with your VoiceOver voice and speed.").smallNote(p)
            } else if #available(iOS 27, *) {      // on iOS 18 it made no difference; 26 isn't checked (docs/APPLE_VOICES.md)
                Text("For a better voice, choose a Siri voice in Settings, Accessibility, Read\u{00A0}&\u{00A0}Speak.").smallNote(p).padding(.bottom, 6)
            }
            if let sample {
            Button { voice.isSpeaking ? voice.stop() : voice.say(sample) } label: {
                HStack { Text(voice.isSpeaking ? "Stop" : "Hear a few lines"); Spacer() }
                    .font(Typeface.body).foregroundStyle(p.body).padding(.vertical, 12).underline(p).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            }
        }
        .onDisappear { voice.stop() }
    }
}

/// Normal in the middle; 0.7 at the left end, twice as fast at the right.
private struct VoiceSlider: View {
    let title: String
    @Binding var value: Double
    let hear: () -> Void
    @Environment(\.palette) private var p
    @State private var finger: Double?
    private func value(at x: Double) -> Double { ((1 + x * (x < 0 ? 0.3 : 1)) * 10).rounded() / 10 }
    private var now: Double { finger.map(value(at:)) ?? value }
    private var words: String { now == 1 ? "Normal" : String(format: "%.1f×", now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text(title); Spacer(); Text(words).foregroundStyle(p.secondary) }.font(Typeface.body).foregroundStyle(p.body)
            Slider(value: Binding(get: { finger ?? (value < 1 ? (value - 1) / 0.3 : value - 1) }, set: { finger = $0 }), in: -1...1) { editing in
                if !editing, let x = finger { value = value(at: x); finger = nil; hear() }
            }
            .tint(p.secondary).frame(minHeight: 44)
            .sensoryFeedback(.selection, trigger: now)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(words)
        .accessibilityAdjustableAction { way in
            let n = ((value + (way == .increment ? 0.1 : -0.1)) * 10).rounded() / 10
            if Voice.range.contains(n) { value = n; hear() }
        }
    }
}
// ==== LEGO END: 47 Voice (Speed, Hearing a Few Lines) ====
