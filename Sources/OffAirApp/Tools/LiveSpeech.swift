import AVFoundation
import Foundation
import ScreenCaptureKit
import Speech

enum SpeechInput { case microphone, system }
enum SpeechEvent {
    case ready
    case transcript(String, final: Bool)
    case failure(String)
}

@MainActor
protocol LiveSpeechSource: AnyObject {
    func start(input: SpeechInput, locale: String, receive: @escaping (SpeechEvent) -> Void)
    func nextPhrase()
    func stop()
}

/// Audio buffers go straight to the local speech recognizer, never to the model provider.
private final class AudioFeed: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    let failed: @Sendable (String) -> Void

    init(failed: @escaping @Sendable (String) -> Void) { self.failed = failed }
    func replace(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.withLock {
            request?.endAudio()
            request = next
        }
    }
    func append(_ buffer: AVAudioPCMBuffer) { lock.withLock { request?.append(buffer) } }
    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, buffer.isValid, buffer.dataReadiness == .ready else { return }
        lock.withLock { request?.appendAudioSampleBuffer(buffer) }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { failed(error.localizedDescription) }
}

@MainActor
final class LiveSpeech: LiveSpeechSource {
    private var engine: AVAudioEngine?
    private var stream: SCStream?
    private var feed: AudioFeed?
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var setup: Task<Void, Never>?
    private var receive: ((SpeechEvent) -> Void)?
    private var session = 0
    private var phrase = 0

    func start(input: SpeechInput, locale: String, receive: @escaping (SpeechEvent) -> Void) {
        stop()
        self.receive = receive
        let token = session
        setup = Task { [weak self] in
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard let self, token == self.session, !Task.isCancelled else { return }
            guard permission == .authorized else {
                self.fail(Strings.tr("Allow speech recognition in System Settings.", "请在系统设置中允许语音识别。", "システム設定で音声認識を許可してください。"))
                return
            }
            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)),
                  recognizer.supportsOnDeviceRecognition else {
                self.fail(Strings.tr("On-device speech recognition is unavailable for this language.", "此语言暂不支持本机语音识别，请检查语言资源。", "この言語のオンデバイス認識が利用できません。"))
                return
            }
            self.recognizer = recognizer
            let feed = AudioFeed { [weak self] message in
                Task { @MainActor in
                    guard let self, token == self.session else { return }
                    self.fail(message)
                }
            }
            self.feed = feed
            do {
                switch input {
                case .microphone:
                    let permitted = await AVCaptureDevice.requestAccess(for: .audio)
                    guard token == self.session else { return }
                    guard permitted else {
                        self.fail(Strings.tr("Allow microphone access in System Settings.", "请在系统设置中允许麦克风访问。", "マイクの使用を許可してください。"))
                        return
                    }
                    let engine = AVAudioEngine()
                    let node = engine.inputNode
                    let format = node.outputFormat(forBus: 0)
                    guard format.sampleRate > 0, format.channelCount > 0 else {
                        self.fail(Strings.tr("No microphone found.", "没有可用的麦克风。", "マイクがありません。"))
                        return
                    }
                    self.engine = engine
                    node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in feed.append(buffer) }
                    self.nextPhrase()
                    engine.prepare()
                    try engine.start()
                case .system:
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                    guard token == self.session else { return }
                    guard let display = content.displays.first else { self.fail(Strings.taskPermission); return }
                    let filter = SCContentFilter(display: display, excludingWindows: [])
                    let config = SCStreamConfiguration()
                    config.capturesAudio = true
                    config.excludesCurrentProcessAudio = true
                    config.sampleRate = 16000
                    config.channelCount = 1
                    config.width = 2
                    config.height = 2
                    config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                    let stream = SCStream(filter: filter, configuration: config, delegate: feed)
                    try stream.addStreamOutput(feed, type: .audio, sampleHandlerQueue: DispatchQueue(label: "offair.speech.audio"))
                    self.stream = stream
                    self.nextPhrase()
                    try await stream.startCapture()
                    guard token == self.session else { try? await stream.stopCapture(); return }
                }
                self.receive?(.ready)
            } catch {
                if token == self.session { self.fail(error.localizedDescription) }
            }
        }
    }

    func nextPhrase() {
        guard let recognizer, let feed else { return }
        phrase += 1
        let turn = phrase
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        feed.replace(request)
        recognition?.cancel()
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failure = error?.localizedDescription
            Task { @MainActor in
                guard let self, turn == self.phrase else { return }
                if let text { self.receive?(.transcript(text, final: final)) }
                else if let failure { self.fail(failure) }
            }
        }
    }

    private func fail(_ message: String) {
        let callback = receive
        stop()
        callback?(.failure(message))
    }

    func stop() {
        session += 1
        phrase += 1
        setup?.cancel()
        setup = nil
        receive = nil
        if let engine { engine.inputNode.removeTap(onBus: 0); engine.stop() }
        engine = nil
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
        feed?.replace(nil)
        feed = nil
        recognition?.cancel()
        recognition = nil
        recognizer = nil
    }
}
