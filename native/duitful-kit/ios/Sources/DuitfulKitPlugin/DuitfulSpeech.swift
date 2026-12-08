import Foundation
import Speech
import AVFoundation

/// "Talk to Kira" (1.80.0): Apple's Speech framework turns a short spoken
/// spend into text for the Voice sheet.
///
/// On-device only. A language whose recogniser can't run on this iPhone
/// (`supportsOnDeviceRecognition` false) is reported as unavailable and the
/// mic stays hidden for it, so audio is never sent to Apple's servers:
/// `requiresOnDeviceRecognition` is always true. Nothing is recorded or
/// kept; the audio buffers go straight into the recogniser and the text goes
/// back to the app.
///
/// One listen at a time, at most `maxSeconds` (30 s), ended early by
/// `silenceSeconds` without a new word, by the person letting go of Kira or
/// tapping the mic (`stop`), or by the app leaving the foreground. The audio
/// session is deactivated every time, so other apps' audio comes back.
///
/// 1.102.4: the audio session (setCategory / setActive) and the engine are
/// switched on and off on `audioQueue`, never the main thread. Activating the
/// session can block for a few hundred milliseconds, and a blocked main thread
/// freezes the WebView's animations (the voice stage snapped open and shut).
final class DuitfulSpeech {
    static let shared = DuitfulSpeech()
    static let maxSeconds: TimeInterval = 30
    /// No new words for this long after the first one: done.
    static let silenceSeconds: TimeInterval = 2.2
    /// Nothing heard at all for this long: done.
    static let firstWordSeconds: TimeInterval = 8

    struct Failure: Error {
        let code: String
        let message: String
    }

    /// Only touched on `audioQueue` (serial, so a stop or the next start
    /// always waits for the one before).
    private let engine = AVAudioEngine()
    private let audioQueue = DispatchQueue(label: "app.duitful.speech.audio", qos: .userInitiated)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var onPartial: ((String) -> Void)?
    private var onLevel: ((Double) -> Void)?
    private var onFinish: ((Result<String, Failure>) -> Void)?
    private var lastText = ""
    private var maxTimer: Timer?
    private var silenceTimer: Timer?
    private var generation = 0

    /// The recogniser to use for a BCP-47 tag: that locale if it runs on this
    /// iPhone, else another region of the same language that does (en-MY →
    /// en-GB / en-US …), else nil.
    /// Tag → the locale that worked (main queue only). Looking through every
    /// region of a language costs time on the main thread at each listen, so
    /// it happens once; a miss isn't kept (a language model may download).
    private static var localeCache: [String: String] = [:]

    static func recognizer(for tag: String) -> SFSpeechRecognizer? {
        let wanted = tag.replacingOccurrences(of: "_", with: "-")
        if let id = localeCache[wanted], let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.supportsOnDeviceRecognition {
            return r
        }
        let r = findRecognizer(wanted)
        if let r = r { localeCache[wanted] = r.locale.identifier }
        return r
    }

    private static func findRecognizer(_ wanted: String) -> SFSpeechRecognizer? {
        if let r = SFSpeechRecognizer(locale: Locale(identifier: wanted)), r.supportsOnDeviceRecognition {
            return r
        }
        let language = wanted.split(separator: "-").first.map(String.init)?.lowercased() ?? wanted.lowercased()
        let candidates = SFSpeechRecognizer.supportedLocales()
            .map { $0.identifier.replacingOccurrences(of: "_", with: "-") }
            .filter { $0.lowercased() == language || $0.lowercased().hasPrefix(language + "-") }
            .sorted()
        for id in candidates {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.supportsOnDeviceRecognition {
                return r
            }
        }
        return nil
    }

    /// {available, onDevice, locale}. available is false unless the words can
    /// be heard on the phone itself.
    static func status(lang: String) -> [String: Any] {
        guard let r = recognizer(for: lang) else {
            return ["available": false, "onDevice": false, "reason": "not-on-device"]
        }
        let auth = SFSpeechRecognizer.authorizationStatus()
        if auth == .denied || auth == .restricted {
            return ["available": true, "onDevice": true, "locale": r.locale.identifier, "reason": "denied"]
        }
        return ["available": r.isAvailable, "onDevice": true, "locale": r.locale.identifier, "reason": ""]
    }

    /// Speech recognition, then the microphone. Answers on the main queue.
    static func authorize(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { done(false) }
                return
            }
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async { done(granted) }
            }
        }
    }

    /// The hints JS sends (`speechStart({ lang, hints })`): strings only,
    /// trimmed, 1–40 characters, no duplicates, at most `maxHints`.
    static let maxHints = 100
    static func cleanHints(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for s in raw {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t.count <= 40 else { continue }
            let key = t.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(t)
            if out.count >= maxHints { break }
        }
        return out
    }

    /// Main queue only. `level` receives a single normalised 0..1 float (~20 Hz)
    /// computed from the buffer's RMS so the UI can animate waves; no audio is
    /// stored or sent anywhere.
    func start(lang: String,
               hints: [String] = [],
               partial: @escaping (String) -> Void,
               level: ((Double) -> Void)? = nil,
               finish: @escaping (Result<String, Failure>) -> Void) {
        guard onFinish == nil else {
            finish(.failure(Failure(code: "BUSY", message: "Already listening")))
            return
        }
        guard let r = Self.recognizer(for: lang), r.isAvailable else {
            finish(.failure(Failure(code: "UNAVAILABLE", message: "Speech isn't available on this iPhone for this language")))
            return
        }
        generation += 1
        onPartial = partial
        onLevel = level
        onFinish = finish
        lastText = ""
        recognizer = r

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        // Never Apple's servers: the words are heard on this iPhone or not at all.
        req.requiresOnDeviceRecognition = true
        req.taskHint = .dictation
        // "nasi" is heard as "Nazi" without these: words the person is
        // likely to say (contextualStrings bias the on-device recogniser too).
        if !hints.isEmpty { req.contextualStrings = hints }
        request = req

        let mine = generation
        // Off the main thread: the session and the engine can take a moment.
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            let failure = self.startAudio(req, mine)
            DispatchQueue.main.async {
                guard self.generation == mine, self.onFinish != nil else { return }
                if let failure = failure {
                    self.end(.failure(failure))
                    return
                }
                self.beginRecognition(r, req, mine)
            }
        }
    }

    /// audioQueue only. nil when the mic is running.
    private func startAudio(_ req: SFSpeechAudioBufferRecognitionRequest, _ mine: Int) -> Failure? {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            return Failure(code: "SPEECH", message: "The microphone is busy")
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return Failure(code: "SPEECH", message: "No microphone input")
        }
        var lastLevelAt: CFAbsoluteTime = 0
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, weak req] buffer, _ in
            req?.append(buffer)
            guard let self = self, let ch = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - lastLevelAt >= 0.048 else { return }
            lastLevelAt = now
            var sum: Float = 0
            for i in 0..<count {
                let s = ch[i]
                sum += s * s
            }
            let rms = sqrtf(sum / Float(count))
            let db = 20.0 * log10(max(Double(rms), 1e-6))
            let norm = max(0.0, min(1.0, (db + 50.0) / 42.0))
            DispatchQueue.main.async {
                guard self.generation == mine, self.onFinish != nil else { return }
                self.onLevel?(norm)
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return Failure(code: "SPEECH", message: "Could not start the microphone")
        }
        return nil
    }

    /// Main queue only.
    private func beginRecognition(_ r: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest, _ mine: Int) {
        task = r.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.generation == mine, self.onFinish != nil else { return }
                if let result = result {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty && text != self.lastText {
                        self.lastText = text
                        self.onPartial?(text)
                        self.arm(silence: Self.silenceSeconds)
                    }
                    if result.isFinal {
                        self.end(.success(text.isEmpty ? self.lastText : text))
                        return
                    }
                }
                if error != nil {
                    // "No speech detected" and the like: whatever was heard.
                    self.end(.success(self.lastText))
                }
            }
        }

        maxTimer = Timer.scheduledTimer(withTimeInterval: Self.maxSeconds, repeats: false) { [weak self] _ in
            self?.stop()
        }
        arm(silence: Self.firstWordSeconds)
    }

    /// Let go, tap the mic, silence or time up: finish with what was heard.
    /// Main queue only.
    func stop() {
        guard onFinish != nil else { return }
        stopAudio(ending: request)
        // The final result normally follows endAudio within a moment.
        let mine = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self, self.generation == mine else { return }
            self.end(.success(self.lastText))
        }
    }

    private func arm(silence seconds: TimeInterval) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.stop()
        }
    }

    /// Queued on audioQueue; deactivate also hands the audio back to other
    /// apps. Never waits on the main thread.
    /// The request is ended after the tap is gone, so no buffer reaches it late.
    private func stopAudio(ending req: SFSpeechAudioBufferRecognitionRequest?, deactivate: Bool = false) {
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if self.engine.isRunning { self.engine.stop() }
            self.engine.inputNode.removeTap(onBus: 0)
            req?.endAudio()
            if deactivate {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func end(_ result: Result<String, Failure>) {
        guard let finish = onFinish else { return }
        onFinish = nil
        onPartial = nil
        onLevel = nil
        maxTimer?.invalidate()
        maxTimer = nil
        silenceTimer?.invalidate()
        silenceTimer = nil
        stopAudio(ending: request, deactivate: true)
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
        finish(result)
    }
}
