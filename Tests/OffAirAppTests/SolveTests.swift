import AppKit
import Foundation
import OffAir
import OffAirKit
import Testing
@testable import OffAirApp

// The Question Helper: a picture goes to a model that answers from a script, and the camera is a stand-in.
// Nothing here goes to the network, to a real camera or to the user's clipboard.
//
// Set OFFAIR_SNAPSHOT_DIR to a folder to get a PNG of the Question Helper.

private let notched = IslandGeometry(screen: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                     notch: NSRect(x: 663.5, y: 950, width: 185, height: 32))

/// Answers every request the way its script says, and keeps the requests.
private final class ScriptedProvider: AIProvider, @unchecked Sendable {
    enum Script {
        case answer([String], AIFinish.Reason)
        case failure(AIError)
        /// Says this much and then nothing more, like a service that is still writing.
        case hanging([String])
    }

    let id = "scripted"
    let name = "Scripted Service"
    let supports: Set<AIFeature> = [.text, .vision, .streaming]
    let model = "model-for-tests"

    private let lock = NSLock()
    private var script: Script
    private var seen: [AIRequest] = []

    init(_ script: Script) {
        self.script = script
    }

    var requests: [AIRequest] { lock.withLock { seen } }

    func play(_ next: Script) {
        lock.withLock { script = next }
    }

    func status() async -> ProviderStatus { .ready }
    func verify() async throws {}

    func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        let script = lock.withLock { () -> Script in
            seen.append(request)
            return self.script
        }
        return AsyncThrowingStream { continuation in
            switch script {
            case .answer(let pieces, let reason):
                pieces.forEach { continuation.yield(.text($0)) }
                continuation.yield(.finished(AIFinish(reason: reason, model: "model-for-tests")))
                continuation.finish()
            case .failure(let error):
                continuation.finish(throwing: error)
            case .hanging(let pieces):
                pieces.forEach { continuation.yield(.text($0)) }
            }
        }
    }
}

/// A camera that gives a picture it was told to give, and records what it was asked to do.
@MainActor
private final class FakeCameraSource: CameraSource {
    let previewView = NSView()
    private(set) var isRunning = false
    private(set) var starts = 0
    private(set) var captures = 0
    private(set) var stops = 0
    var startResult: Result<Void, CameraFailure> = .success(())
    var photo: Result<QuestionImage, CameraFailure> = .failure(.noPicture)
    /// When set, the next start or photo waits until `finishStart()` or `finishCapture()` is called.
    var holdsStart = false
    var holdsCapture = false
    private var pendingStart: ((Result<Void, CameraFailure>) -> Void)?
    private var pendingCapture: ((Result<QuestionImage, CameraFailure>) -> Void)?

    func start(completion: @escaping (Result<Void, CameraFailure>) -> Void) {
        starts += 1
        if holdsStart {
            pendingStart = completion
            return
        }
        switch startResult {
        case .success:
            isRunning = true
            completion(.success(()))
        case .failure(let failure):
            isRunning = false
            completion(.failure(failure))
        }
    }

    func capture(completion: @escaping (Result<QuestionImage, CameraFailure>) -> Void) {
        captures += 1
        guard isRunning else {
            completion(.failure(.unavailable))
            return
        }
        if holdsCapture {
            pendingCapture = completion
            return
        }
        completion(photo)
    }

    func stop() {
        stops += 1
        isRunning = false
    }

    /// Calls a start that was waiting, even if the camera was stopped in the meantime.
    func finishStart() {
        let completion = pendingStart
        pendingStart = nil
        completion?(.success(()))
    }

    /// Calls a photo that was waiting, even if the camera was stopped in the meantime.
    func finishCapture() {
        let completion = pendingCapture
        pendingCapture = nil
        completion?(photo)
    }
}

@MainActor
private func settle(_ seconds: TimeInterval = 0.3) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
}

/// Lets what is waiting on the main actor run until a condition holds, for five seconds at most.
@MainActor
private func wait(until done: @MainActor () -> Bool) async {
    for _ in 0..<200 where !done() {
        try? await Task.sleep(nanoseconds: 25_000_000)
    }
}

@MainActor
private func scratchService() -> AIService {
    AIService(settings: AISettings(defaults: UserDefaults(suiteName: "offair-tests-" + UUID().uuidString)!))
}

/// The windows of these tests are fully transparent and ignore the mouse, so nothing shows up on screen.
@MainActor
private func prepare(_ pane: PaneController) {
    pane.pane.window.alphaValue = 0
    pane.pane.window.ignoresMouseEvents = true
    pane.pane.window.orderFrontRegardless()
    settle()
}

@MainActor
private func makeSolve(_ provider: ScriptedProvider, _ camera: FakeCameraSource) throws -> (pane: PaneController, solve: SolveTool) {
    NSApplication.shared.appearance = NSAppearance(named: .aqua)
    // The mode is kept in the tool's settings, which live in the standard defaults. Start each test from quick.
    UserDefaults.standard.removeObject(forKey: "tool.solve.explain")
    let service = scratchService()
    service.add(provider)
    let pane = PaneController(manifest: SolveTool.manifest, frame: NSRect(x: 200, y: 200, width: 520, height: 600), ai: service) {
        SolveTool(context: $0, camera: camera)
    }
    prepare(pane)
    return (pane, try #require(pane.tool as? SolveTool))
}

@MainActor
private func press(_ control: NSControl) throws {
    #expect(NSApp.sendAction(try #require(control.action), to: control.target, from: control))
}

@MainActor
private func snapshot(_ view: NSView?, _ name: String) throws {
    guard let dir = ProcessInfo.processInfo.environment["OFFAIR_SNAPSHOT_DIR"], !dir.isEmpty else { return }
    let view = try #require(view)
    let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let data = try #require(rep.representation(using: .png, properties: [:]))
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
}

/// A picture with a question on it, drawn into memory. It is not taken from anywhere.
@MainActor
private func testQuestionPNG(width: Int = 640, height: Int = 360) throws -> Data {
    let size = NSSize(width: width, height: height)
    let image = NSImage(size: size, flipped: false) { rect in
        NSColor.white.setFill()
        rect.fill()
        let text = "2 + 2 = ?" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: max(24, CGFloat(height) * 0.22), weight: .semibold),
            .foregroundColor: NSColor.black,
        ]
        let textSize = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: (rect.width - textSize.width) / 2, y: (rect.height - textSize.height) / 2), withAttributes: attributes)
        return true
    }
    let tiff = try #require(image.tiffRepresentation)
    let rep = try #require(NSBitmapImageRep(data: tiff))
    return try #require(rep.representation(using: .png, properties: [:]))
}

@MainActor
private func testQuestionImage(width: Int = 640, height: Int = 360) throws -> QuestionImage {
    try #require(QuestionImage.normalized(from: try testQuestionPNG(width: width, height: height)))
}

/// A noisy picture with transparency, too large to go as PNG, drawn into memory.
@MainActor
private func noisyAlphaPNG(width: Int, height: Int) throws -> Data {
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0))
    let bytes = try #require(rep.bitmapData)
    var state: UInt32 = 123456789
    for index in 0..<(rep.bytesPerRow * height) {
        state = state &* 1664525 &+ 1013904223
        bytes[index] = UInt8(truncatingIfNeeded: state >> 16)
    }
    return try #require(rep.representation(using: .png, properties: [:]))
}

@MainActor
@Test func solveReadsAPictureAndAnswersQuickly() async throws {
    let provider = ScriptedProvider(.answer(["The answer is 4."], .complete))
    let camera = FakeCameraSource()
    let (pane, solve) = try makeSolve(provider, camera)
    defer {
        pane.pane.window.orderOut(nil)
        UserDefaults.standard.removeObject(forKey: "tool.solve.explain")
    }

    // The app comes with it, and it is visible to everyone watching the screen.
    #expect(BuiltInTools.registry.tool(id: "solve") != nil)
    #expect(SolveTool.manifest.surface == .shared)
    #expect(SolveTool.manifest.needs == [.camera, .aiAnswer, .network])
    #expect(!pane.canHide)
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .visible)
    #expect(!pane.pane.window.isHiddenFromScreenSharing, "according to the window server")
    #expect(solve.image == nil)
    #expect(!solve.solveButton.isEnabled, "nothing to send without a picture")
    #expect(solve.transcript.placeholder == Strings.solveEmpty(service: "Scripted Service", model: "model-for-tests"))
    try snapshot(pane.pane.window.contentView?.superview, "solve-empty")

    let picture = try testQuestionImage()
    solve.setImage(picture)
    #expect(solve.image == picture)
    #expect(solve.solveButton.isEnabled)
    #expect(solve.transcript.placeholder == Strings.solveReady(service: "Scripted Service", model: "model-for-tests"))

    // Quick answer: the answer first, and the picture goes with the question.
    try press(solve.solveButton)
    #expect(solve.isAnswering)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string == "The answer is 4.\n")
    #expect(provider.requests.count == 1)
    let request = try #require(provider.requests.first)
    #expect(request.instructions == SolveTool.quickInstructions)
    #expect(request.preference == .fast)
    let message = try #require(request.messages.first)
    #expect(message.role == .user)
    #expect(message.parts.count == 2)
    guard case .image(let data, let mediaType) = message.parts[0] else {
        Issue.record("the question has no picture")
        return
    }
    #expect(data == picture.data)
    #expect(mediaType == "image/png")
    guard case .text(let text) = message.parts[1] else {
        Issue.record("the question has no text")
        return
    }
    #expect(text == "Solve this question. Give the answer first.")
    settle()
    try snapshot(pane.pane.window.contentView?.superview, "solve-answered")

    // Explain mode, with something added for the model.
    solve.modeControl.selectedSegment = 1
    try press(solve.modeControl)
    solve.noteField.stringValue = "Only the final number"
    provider.play(.answer(["Step 1: add.", "\nAnswer: 4"], .complete))
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 2)
    let explained = try #require(provider.requests.last)
    #expect(explained.instructions == SolveTool.explainInstructions)
    #expect(explained.preference == .balanced)
    #expect(explained.messages.first?.text.contains("Only the final number") == true)
    #expect(solve.transcript.string == "Step 1: add.\nAnswer: 4\n")

    // Nothing is sent without a picture.
    try press(solve.clearButton)
    #expect(solve.image == nil)
    #expect(!solve.solveButton.isEnabled)
    #expect(solve.transcript.string.isEmpty)
    #expect(solve.transcript.placeholder == Strings.solveEmpty(service: "Scripted Service", model: "model-for-tests"))
    solve.solve()
    #expect(provider.requests.count == 2)
    #expect(solve.transcript.string == Strings.solveNoImage + "\n")
}

@MainActor
@Test func solveTakesAPhotoAndStopsTheCamera() throws {
    let provider = ScriptedProvider(.answer(["Four."], .complete))
    let camera = FakeCameraSource()
    let picture = try testQuestionImage()
    camera.photo = .success(picture)
    let (pane, solve) = try makeSolve(provider, camera)
    defer { pane.pane.window.orderOut(nil) }

    #expect(!camera.isRunning)
    #expect(solve.takePhotoButton.isHidden)
    try press(solve.cameraButton)
    #expect(camera.starts == 1)
    #expect(camera.isRunning)
    #expect(!solve.takePhotoButton.isHidden)
    #expect(!camera.previewView.isHidden)

    // Taking a photo stops the live picture and keeps the photo.
    try press(solve.takePhotoButton)
    #expect(camera.captures == 1)
    #expect(solve.image == picture)
    #expect(!camera.isRunning)
    #expect(solve.takePhotoButton.isHidden)
    #expect(camera.previewView.isHidden)

    // Leaving the front stops a camera that is still on, and the photo stays.
    try press(solve.cameraButton)
    #expect(camera.isRunning)
    solve.deactivate()
    #expect(!camera.isRunning)
    #expect(solve.takePhotoButton.isHidden)
    #expect(solve.image == picture)
    #expect(camera.stops >= 2)

    // A camera that will not start says why, and leaves the picture alone.
    camera.startResult = .failure(.notAuthorized)
    solve.setImage(picture)
    try press(solve.cameraButton)
    #expect(!camera.isRunning)
    #expect(solve.takePhotoButton.isHidden)
    #expect(solve.transcript.string.contains(Strings.solveCameraNotAuthorized))
    #expect(solve.image == picture)
}

@MainActor
@Test func solveDropsCameraWorkThatCameBackLate() throws {
    let provider = ScriptedProvider(.answer(["Four."], .complete))
    let camera = FakeCameraSource()
    let picture = try testQuestionImage()
    let (pane, solve) = try makeSolve(provider, camera)
    defer { pane.pane.window.orderOut(nil) }

    // While the system asks for permission, nothing else can be sent, and starting over drops the request.
    solve.setImage(picture)
    camera.holdsStart = true
    try press(solve.cameraButton)
    #expect(camera.starts == 1)
    #expect(!solve.cameraButton.isEnabled)
    #expect(!solve.solveButton.isEnabled)
    try press(solve.clearButton)
    #expect(solve.image == nil)
    camera.finishStart()
    #expect(solve.takePhotoButton.isHidden)
    #expect(solve.transcript.string.isEmpty)
    #expect(solve.cameraButton.isEnabled)
    #expect(!solve.solveButton.isEnabled)

    // A photo still being taken when the question is cleared does not replace the cleared question.
    camera.holdsStart = false
    try press(solve.cameraButton)
    #expect(camera.isRunning)
    camera.holdsCapture = true
    try press(solve.takePhotoButton)
    #expect(camera.captures == 1)
    #expect(!solve.takePhotoButton.isEnabled)
    try press(solve.clearButton)
    #expect(!camera.isRunning)
    camera.finishCapture()
    #expect(solve.image == nil)
    #expect(solve.transcript.string.isEmpty)
    #expect(solve.takePhotoButton.isHidden)
    #expect(solve.cameraButton.isEnabled)
    #expect(!solve.solveButton.isEnabled)
}

@MainActor
@Test func solveDropsRefusedAnswersAndKeepsThePicture() async throws {
    let provider = ScriptedProvider(.answer(["To do that, first"], .refused(category: "test")))
    let camera = FakeCameraSource()
    let (pane, solve) = try makeSolve(provider, camera)
    defer { pane.pane.window.orderOut(nil) }
    let picture = try testQuestionImage()
    solve.setImage(picture)

    // A service that declines has not answered, whatever it wrote before it declined.
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string == Strings.chatRefused + "\n")
    #expect(solve.image == picture)

    // A failure says what went wrong and keeps the picture for another try.
    provider.play(.failure(.missingKey(provider: "scripted")))
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string.hasSuffix(Strings.chatNoKey + "\n"))
    #expect(solve.image == picture)

    // An answer that hit the length limit is kept, and marked.
    provider.play(.answer(["Once upon"], .lengthLimit))
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string == "Once upon\n" + Strings.chatCutOff + "\n")
    #expect(solve.image == picture)

    // Stopping keeps what had arrived.
    provider.play(.hanging(["Let me think"]))
    try press(solve.solveButton)
    await wait { solve.transcript.string.hasSuffix("Let me think") }
    #expect(solve.isAnswering)
    #expect(solve.solveButton.title == Strings.solveStop)
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string == "Let me think\n")
    #expect(solve.image == picture)

    // Starting over drops an answer that is still on its way.
    provider.play(.hanging(["Still"]))
    try press(solve.solveButton)
    await wait { solve.transcript.string.hasSuffix("Still") && solve.isAnswering }
    try press(solve.clearButton)
    #expect(!solve.isAnswering)
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(solve.transcript.string.isEmpty)
    #expect(solve.image == nil)
}

@MainActor
@Test func solveIsNotOfferedInTheIsland() throws {
    _ = NSApplication.shared
    let registry = ToolRegistry()
    try registry.register(NoteTool.self)
    try registry.register(SolveTool.self)
    let island = IslandController(geometry: notched, registry: registry)
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    defer { island.pane.window.orderOut(nil) }
    settle()
    #expect(island.tools.map(\.id) == ["note"], "a tool that captures and answers is not offered in the hidden island")
    #expect(island.tool("solve") == nil)
}

@MainActor
@Test func questionImageFitsWhatTheServicesTake() throws {
    let picture = try testQuestionImage()
    #expect(picture.mediaType == "image/png")
    #expect(QuestionImage.normalized(from: picture.data) == picture)
    #expect(QuestionImage.normalized(from: Data()) == nil)
    #expect(QuestionImage.normalized(from: Data("not a picture".utf8)) == nil)
    #expect(QuestionImage.load(from: URL(fileURLWithPath: "/nonexistent-question.png")) == nil)

    // A picture larger than the limit is reduced and encoded for upload.
    let big = try testQuestionPNG(width: 2200, height: 1100)
    let small = try #require(QuestionImage.normalized(from: big))
    #expect(small.mediaType == "image/jpeg" || small.mediaType == "image/png")
    #expect(small.data.count <= QuestionImage.maxBytes)
    #expect(small.data != big)

    // A large picture with transparency is put on white and goes as JPEG, still under the limit.
    let noisy = try noisyAlphaPNG(width: 1400, height: 1400)
    #expect(noisy.count > QuestionImage.maxBytes)
    let flattened = try #require(QuestionImage.normalized(from: noisy))
    #expect(flattened.mediaType == "image/jpeg")
    #expect(flattened.data.count <= QuestionImage.maxBytes)
    #expect(flattened.preview != nil)

    // A pasteboard of its own, so the user's clipboard is never touched.
    let pasteboard = NSPasteboard.withUniqueName()
    pasteboard.clearContents()
    #expect(pasteboard.setData(picture.data, forType: .png))
    #expect(QuestionImage.from(pasteboard: pasteboard) == picture)
    pasteboard.releaseGlobally()
}
