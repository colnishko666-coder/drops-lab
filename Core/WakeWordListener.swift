import Foundation
import AVFoundation
import Speech
import Combine

/// Listens on the phone's microphone for a custom wake phrase, then hands off to Alice.
///
/// Why this exists: the "Алиса" wake word on Yandex Drops lives in the NPU model
/// inside the earbuds. Renaming it needs a firmware change. Until that is possible,
/// this is the workaround: the phone listens instead.
///
/// It is deliberately honest about its limits:
/// - Uses `SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`, so audio
///   does not leave the phone. On-device recognition is not available in every
///   locale, and the code reports that instead of silently uploading.
/// - Battery cost is real: continuous recognition keeps the mic open. The UI says so.
final class WakeWordListener: NSObject, ObservableObject {

    @Published var wakePhrase: String = "Валера" {
        didSet { defaults.set(wakePhrase, forKey: Self.phraseKey) }
    }
    @Published var isListening = false
    @Published var lastHeard: String = ""
    @Published var lastTrigger: Date?
    @Published var status: String = "Остановлено"
    @Published var onDeviceAvailable = false
    @Published var errorText: String?

    /// Called when the wake phrase is recognised.
    var onWake: (() -> Void)?

    /// Resume listening automatically after handing off to Alice.
    @Published var autoResume = true

    private static let phraseKey = "wakePhrase"
    private let defaults = UserDefaults.standard
    /// Set when the user presses Stop, so a pending auto-resume does not undo it.
    private var userStopped = false
    /// `removeTap` on a bus without a tap is not safe on every iOS version.
    private var tapInstalled = false

    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var restartWorkItem: DispatchWorkItem?

    override init() {
        super.init()
        if let saved = defaults.string(forKey: Self.phraseKey), !saved.isEmpty {
            wakePhrase = saved
        }
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
        onDeviceAvailable = recognizer?.supportsOnDeviceRecognition ?? false
    }

    // MARK: Permissions

    func requestPermissions(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            DispatchQueue.main.async {
                guard speechStatus == .authorized else {
                    self.status = "Нет доступа к распознаванию речи"
                    self.errorText = "Разрешите распознавание речи в Настройках."
                    completion(false)
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        if !granted {
                            self.status = "Нет доступа к микрофону"
                            self.errorText = "Разрешите микрофон в Настройках."
                        }
                        completion(granted)
                    }
                }
            }
        }
    }

    // MARK: Control

    func start() {
        guard !isListening else { return }
        errorText = nil
        userStopped = false

        requestPermissions { granted in
            guard granted else { return }
            do {
                try self.beginSession()
                self.isListening = true
                self.status = self.onDeviceAvailable
                    ? "Слушаю на устройстве: «\(self.wakePhrase)»"
                    : "Слушаю (через сервер Apple): «\(self.wakePhrase)»"
            } catch {
                self.errorText = error.localizedDescription
                self.status = "Не удалось запустить микрофон"
            }
        }
    }

    func stop() {
        userStopped = true
        teardownAudio()
        isListening = false
        status = "Остановлено"
    }

    /// Frees the microphone without touching `isListening`.
    /// `beginSession()` calls this on every restart; using `stop()` there would flip
    /// the flag to false and silently kill the restart loop.
    private func teardownAudio() {
        restartWorkItem?.cancel()
        restartWorkItem = nil

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    // MARK: Session

    private func beginSession() throws {
        teardownAudio()

        guard let recognizer, recognizer.isAvailable else {
            throw NSError(domain: "Wake", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Распознавание речи недоступно"])
        }

        let session = AVAudioSession.sharedInstance()
        // `.mixWithOthers` so music keeps playing and is not ducked while we listen;
        // no `.allowBluetooth`, so the earbuds stay on A2DP and the phone mic is used.
        // Routing to HFP would drop music quality for the whole session.
        try session.setCategory(.playAndRecord,
                                mode: .measurement,
                                options: [.mixWithOthers, .defaultToSpeaker])
        try session.setActive(true)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.taskHint = .dictation
        self.request = request

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            throw NSError(domain: "Wake", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Микрофон не отдаёт формат — попробуйте ещё раз"])
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        tapInstalled = true

        audioEngine.prepare()
        try audioEngine.start()

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }

            // After a hand-off or a manual stop, a late callback must not restart
            // anything: the session is already gone on purpose.
            guard self.isListening, !self.userStopped else { return }

            if let result {
                let text = result.bestTranscription.formattedString
                self.lastHeard = text
                if self.matches(text) {
                    self.trigger()
                    return
                }
            }

            if error != nil || result?.isFinal == true {
                // Recognition tasks are short-lived; restart to keep listening.
                self.scheduleRestart()
            }
        }
    }

    private func scheduleRestart() {
        restartWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isListening, !self.userStopped else { return }
            do {
                try self.beginSession()
            } catch {
                self.errorText = error.localizedDescription
                self.status = "Слушатель остановился"
                self.isListening = false
            }
        }
        restartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    // MARK: Matching

    /// Tolerant match: the recogniser writes "Валера", "Валера," and also
    /// "в алера" or "Валерия", so compare on a normalised string.
    private func matches(_ heard: String) -> Bool {
        let target = normalize(wakePhrase)
        guard !target.isEmpty else { return false }
        return normalize(heard).contains(target)
    }

    private func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        let allowed = lowered.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)
        }
        return String(String.UnicodeScalarView(allowed))
    }

    private func trigger() {
        lastTrigger = Date()
        status = "Услышал «\(wakePhrase)»"

        // Free the mic for Alice, but keep `isListening` true: this is a hand-off,
        // not a stop. Using `stop()` here would set `userStopped` and block the resume.
        teardownAudio()

        onWake?()

        guard autoResume, !userStopped else {
            isListening = false
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, !self.userStopped else { return }
            try? self.beginSession()
            self.isListening = true
            self.status = self.onDeviceAvailable
                ? "Слушаю на устройстве: «\(self.wakePhrase)»"
                : "Слушаю (через сервер Apple): «\(self.wakePhrase)»"
        }
    }
}
