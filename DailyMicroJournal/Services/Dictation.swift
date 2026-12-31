import AVFoundation
import Observation
import Speech

/// `text` with `words` carrying on from it. A new line the writer typed is left as it is.
func addWords(_ text: String, _ words: String) -> String {
    if words.isEmpty { return text }
    if text.isBlank { return words }
    if text.last?.isWhitespace == true { return text + words }
    return "\(text) \(words)"
}

/// Puts together what the recogniser reports. After a pause some iOS versions start afresh and
/// others carry the earlier words along, and either must come out as each word once.
struct Transcript {
    private var settled = ""
    private var current = ""

    var text: String { addWords(settled, current) }

    mutating func hear(_ heard: String, endsSegment: Bool) {
        var piece = heard.trimmed
        if !settled.isEmpty {
            if piece.hasPrefix(settled) {
                piece = String(piece.dropFirst(settled.count)).trimmed
            } else if endsSegment && settled.hasSuffix(piece) {
                piece = ""  // The same words reported a second time.
            }
        }
        current = piece
        if endsSegment {
            settled = text
            current = ""
        }
    }
}

enum DictationError: Error {
    /// No model for this language on this phone.
    case unsupported
    case microphone
}

/// One go at speaking instead of typing. The words are made out on the phone: the sound is not sent
/// anywhere, and it is not stored.
@MainActor
@Observable
final class Dictation {
    private(set) var text = ""
    private(set) var seconds = 0
    private(set) var failed = false

    @ObservationIgnored private var transcript = Transcript()
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var done = false

    enum Access {
        case allowed, noMicrophone, noRecognition
    }

    static func requestAccess() async -> Access {
        guard await AVAudioApplication.requestRecordPermission() else { return .noMicrophone }
        return await recognitionAllowed() ? .allowed : .noRecognition
    }

    private nonisolated static func recognitionAllowed() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    func start() throws {
        guard let recognizer = SFSpeechRecognizer()
            ?? Locale.preferredLanguages.first.flatMap({ SFSpeechRecognizer(locale: Locale(identifier: $0)) }),
            recognizer.supportsOnDeviceRecognition, recognizer.isAvailable
        else { throw DictationError.unsupported }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        // Never to Apple's servers.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request

        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            release()
            throw DictationError.microphone
        }
        Self.tap(engine.inputNode, format: format, into: request)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            release()
            throw DictationError.microphone
        }
        task = Self.recognize(recognizer, request) { [weak self] heard, endsSegment, finished, error in
            self?.receive(heard, endsSegment: endsSegment, finished: finished, error: error)
        }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                self?.seconds += 1
            }
        }
    }

    // Outside the main actor: the system calls these from its own threads.

    private nonisolated static func tap(_ node: AVAudioInputNode, format: AVAudioFormat,
                                        into request: SFSpeechAudioBufferRecognitionRequest) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func recognize(
        _ recognizer: SFSpeechRecognizer, _ request: SFSpeechRecognitionRequest,
        report: @escaping @MainActor (String?, Bool, Bool, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let heard = result?.bestTranscription.formattedString
            let finished = result?.isFinal ?? false
            let endsSegment = finished || result?.speechRecognitionMetadata != nil
            let failed = error != nil
            // The main queue keeps the reports in order.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { report(heard, endsSegment, finished, failed) }
            }
        }
    }

    private func receive(_ heard: String?, endsSegment: Bool, finished: Bool, error: Bool) {
        if let heard {
            transcript.hear(heard, endsSegment: endsSegment)
            text = transcript.text
        }
        if error && !done {
            // Hearing nothing is reported as an error too; only failing at once means it never started.
            if text.isEmpty && seconds < 2 { failed = true }
            stopListening()
        }
        if finished || error { done = true }
    }

    private func stopListening() {
        timer?.cancel()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio()
    }

    /// Stops listening, waits for the rest of the sound to be worked through and returns the text.
    func finish() async -> String {
        stopListening()
        for _ in 0..<60 where !done && task != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        task?.cancel()
        release()
        return text
    }

    /// Stops and forgets what was said.
    func cancel() {
        stopListening()
        done = true
        task?.cancel()
        release()
    }

    private func release() {
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
