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
    private var queued: [Script] = []

    func enqueue(_ scripts: [Script]) {
        lock.withLock { queued.append(contentsOf: scripts) }
    }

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
            return queued.isEmpty ? self.script : queued.removeFirst()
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
    UserDefaults.standard.removeObject(forKey: "tool.solve.action")
    let service = scratchService()
    service.add(provider)
    let pane = PaneController(manifest: SolveTool.manifest, frame: NSRect(origin: NSPoint(x: 200, y: 160), size: SolveTool.manifest.window.defaultSize), ai: service) {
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
@Test func onlyAToolThatDeclaredItGetsAnAnswer() async throws {
    let provider = ScriptedProvider(.answer(["Yes."], .complete))
    let service = scratchService()
    service.add(provider)

    let undeclared = ToolAI(service: service, manifest: NoteTool.manifest)
    #expect(!undeclared.isDeclared)
    #expect(undeclared.destination?.service == nil)
    await #expect(throws: AIError.notDeclared(tool: "note")) {
        for try await _ in undeclared.respond(AIRequest(prompt: "Hello")) {}
    }
    #expect(provider.requests.isEmpty)

    let declared = ToolAI(service: service, manifest: SolveTool.manifest)
    #expect(declared.isDeclared)
    #expect(declared.destination?.service == "Scripted Service")
    #expect(await declared.status() == .ready)
    var text = ""
    for try await event in declared.respond(AIRequest(prompt: "Hello")) {
        if case .text(let piece) = event { text += piece }
    }
    #expect(text == "Yes.")

    // A host without services, and a context that was given none.
    await #expect(throws: AIError.noProvider) {
        for try await _ in ToolAI(service: nil, manifest: SolveTool.manifest).respond(AIRequest(prompt: "Hello")) {}
    }
    await #expect(throws: AIError.notDeclared(tool: "")) {
        for try await _ in ToolAI.none.respond(AIRequest(prompt: "Hello")) {}
    }
}

@MainActor
@Test func solveReadsAPictureAndAnswersQuickly() async throws {
    let provider = ScriptedProvider(.answer(["The answer is 4."], .complete))
    let camera = FakeCameraSource()
    let (pane, solve) = try makeSolve(provider, camera)
    defer {
        pane.pane.window.orderOut(nil)
        UserDefaults.standard.removeObject(forKey: "tool.solve.explain")
        UserDefaults.standard.removeObject(forKey: "tool.solve.action")
    }

    // The queue gets the same protection as the other tools, including the original camera flow.
    #expect(BuiltInTools.registry.tool(id: "solve") != nil)
    #expect(SolveTool.manifest.surface == .hidden)
    #expect(SolveTool.manifest.needs == [.camera, .screenCapture, .aiAnswer, .network])
    #expect(pane.pane.isProtected)
    #expect(pane.pane.hidesContentWhileFailing)
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing, "according to the window server")
    #expect(solve.image == nil)
    #expect(!solve.solveButton.isEnabled, "nothing to send without a picture")
    #expect(solve.transcript.placeholder == Strings.solveEmpty(service: "Scripted Service", model: "model-for-tests"))
    #expect(solve.dropView.bounds.height >= 160)
    #expect(solve.scroll.bounds.height >= 120)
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
    #expect(request.instructions == WorkbenchActions.quick.instructions)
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
    solve.modeControl.selectItem(at: 1)
    solve.modeControl.onChange?()
    solve.noteField.stringValue = "Only the final number"
    provider.play(.answer(["Step 1: add.", "\nAnswer: 4"], .complete))
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 2)
    let explained = try #require(provider.requests.last)
    #expect(explained.instructions == WorkbenchActions.explain.instructions)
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
    #expect(solve.transcript.string == Strings.aiRefused + "\n")
    #expect(solve.image == picture)

    // A failure says what went wrong and keeps the picture for another try.
    provider.play(.failure(.missingKey(provider: "scripted")))
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string.hasSuffix(Strings.aiNoKey + "\n"))
    #expect(solve.image == picture)

    // An answer that hit the length limit is kept, and marked.
    provider.play(.answer(["Once upon"], .lengthLimit))
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(solve.transcript.string == "Once upon\n" + Strings.aiCutOff + "\n")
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
@Test func solveOpensInTheProtectedIsland() async throws {
    _ = NSApplication.shared
    let registry = ToolRegistry()
    try registry.register(NoteTool.self)
    try registry.register(SolveTool.self)
    let service = scratchService()
    let provider = ScriptedProvider(.answer(["4"], .complete))
    service.add(provider)
    let island = IslandController(geometry: notched, size: .medium, registry: registry, ai: service)
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    defer { island.pane.window.orderOut(nil) }
    settle()
    #expect(island.tools.map(\.id) == ["note", "solve"])
    island.showTool("solve")
    island.setPinned(true)
    let solve = try #require(island.tool("solve") as? SolveTool)
    solve.modeControl.selectItem(at: 0)
    solve.autoButton.state = .on
    solve.load([.text("2+2?")])
    await wait { !solve.isImporting && !solve.isAnswering }
    #expect(solve.transcript.string == "4\n")
    #expect(island.pane.window.isHiddenFromScreenSharing)
    #expect(island.pane.hidesContentWhileFailing)
    settle(0.4)
    try snapshot(island.pane.window.contentView, "workbench-island")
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
    guard case .image(let data) = SolveImport.sources(from: pasteboard).first else {
        Issue.record("missing pasteboard image")
        return
    }
    #expect(QuestionImage.normalized(from: data) == picture)
    pasteboard.releaseGlobally()
}

@Test func solveSplitsQuestionListsWithoutLosingOptions() {
    #expect(SolveImport.split("  \n \t ") == [])
    #expect(SolveImport.split("  Red? \r\nGreen?\nBlue?") == ["Red?", "Green?", "Blue?"])
    #expect(SolveImport.split("Name?\nFirst and last\n \nAge?") == ["Name?\nFirst and last", "Age?"])
    #expect(SolveImport.split("1、满意度？\nA. 高\nB. 低\n2. 原因？\n请简述") ==
            ["1、满意度？\nA. 高\nB. 低", "2. 原因？\n请简述"])
    #expect(SolveImport.split("Q1: 2 + 2?\nA) 3\nB) 4\nQ2: 1 + 2?") == ["Q1: 2 + 2?\nA) 3\nB) 4", "Q2: 1 + 2?"])
    #expect(SolveImport.split("Pick one\nA. Yes\nB. No") == ["Pick one\nA. Yes\nB. No"])
    #expect(SolveImport.split("1.5 + 2?\n5.5 + 1?") == ["1.5 + 2?", "5.5 + 1?"])
}

@MainActor
@Test func solveImportsMixedFilesAndPDFPagesInOrder() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let picture = try testQuestionPNG()
    let file = root.appendingPathComponent("one.png")
    try picture.write(to: file)
    let note = root.appendingPathComponent("two.txt")
    try Data("\u{feff}First?\nSecond?".utf8).write(to: note)
    let pdf = root.appendingPathComponent("three.pdf")
    var box = CGRect(x: 0, y: 0, width: 180, height: 220)
    let writer = try #require(CGContext(pdf as CFURL, mediaBox: &box, nil))
    for width in [20, 80] {
        writer.beginPDFPage(nil)
        writer.fill(CGRect(x: 8, y: 8, width: width, height: 50))
        writer.endPDFPage()
    }
    writer.closePDF()

    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    #expect(board.writeObjects([file, note, pdf] as [NSURL]))
    let sources = SolveImport.sources(from: board)
    #expect(sources.count == 3)
    var result = SolveImport(existing: [])
    await result.read(sources + [.image(Data([1, 2])), .text("Last?")])
    #expect(result.skipped == 1)
    #expect(result.inputs.map(\.title) == ["one.png", "First?", "Second?", "three.pdf · 1", "three.pdf · 2", "Last?"])
    let images = result.inputs.compactMap { input -> QuestionImage? in
        if case .picture(let picture, _) = input { return picture }
        return nil
    }
    #expect(images.count == 3)
    #expect(images.first?.data == picture)
    #expect(images.last?.mediaType == "image/jpeg")
    #expect(images.last?.preview != nil)
    #expect(Set(images.map(\.data)).count == 3)
    var bulk = SolveImport(existing: [])
    await bulk.read([.text(Array(repeating: "Next?", count: SolveImport.maxItems + 1).joined(separator: "\n"))])
    #expect(bulk.inputs.count == SolveImport.maxItems)
    #expect(bulk.full)
}

@MainActor
@Test func solveRunsQueueInOrderAndRetriesOnlyFailures() async throws {
    let provider = ScriptedProvider(.answer(["18"], .complete))
    provider.enqueue([.answer(["4"], .complete), .failure(.invalidRequest("Bad picture")),
                      .answer(["withdrawn"], .refused(category: nil)), .answer(["Partial"], .lengthLimit),
                      .answer(["  "], .complete)])
    let (pane, solve) = try makeSolve(provider, FakeCameraSource())
    defer { pane.pane.window.orderOut(nil) }
    let picture = try testQuestionImage()
    solve.load([.text("2 + 2?"), .image(picture.data), .text("Third?\nFourth?\nFifth?\n9 + 9?")])
    await wait { !solve.isImporting }
    #expect(solve.batch.items.count == 6)
    #expect(provider.requests.isEmpty)
    #expect(solve.autoButton.state == .off)
    solve.noteField.stringValue = "  Be concise. "
    try press(solve.solveButton)
    #expect(!solve.chooseButton.isEnabled)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 6)
    #expect(provider.requests.allSatisfy { $0.messages.count == 1 && $0.messages[0].text.contains("Be concise.") })
    let second = try #require(provider.requests.dropFirst().first)
    #expect(second.messages.first?.parts.first == .image(picture.data, mediaType: picture.mediaType))
    #expect(provider.requests.last?.messages.first?.text.hasSuffix("9 + 9?") == true)
    #expect(solve.batch.items.map(\.state) == [.complete, .failed, .refused, .truncated, .failed, .complete])
    #expect(!solve.batch.answerKey.contains("withdrawn"))
    #expect(!String(decoding: solve.batch.csv, as: UTF8.self).contains("withdrawn"))
    #expect(solve.batch.items[4].notice == Strings.batchEmptyAnswer)
    solve.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    #expect(solve.image == picture)
    #expect(solve.transcript.string.contains("Bad picture"))
    #expect(solve.solveButton.title == "\(Strings.batchRetry) (3)")
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 9)
    #expect(solve.batch.items.map(\.state) == [.complete, .complete, .refused, .complete, .complete, .complete])
    #expect(solve.batch.items.first?.answer == "4")
    #expect(!solve.solveButton.isEnabled)
    solve.select(0, user: true)
    try press(solve.redoButton)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 10)
    #expect(solve.batch.items.first?.answer == "18")
    try press(solve.removeButton)
    #expect(solve.batch.items.count == 5)
    #expect(solve.selectedIndex == 0)
    #expect(solve.image == picture)
}

@MainActor
@Test func solveAutoStartsNewItemsAndKeepsCompletedRows() async throws {
    let provider = ScriptedProvider(.answer(["4"], .complete))
    let camera = FakeCameraSource()
    let (pane, solve) = try makeSolve(provider, camera)
    defer { pane.pane.window.orderOut(nil) }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("1. What is 2 + 2?\nA. 3\nB. 4\n2. What is 9 × 2?\n3. What is the capital of Japan?\n4. How many sides does a square have?", forType: .string)
    solve.autoButton.state = .on
    provider.enqueue([.answer(["B. 4"], .complete), .answer(["18"], .complete),
                      .answer(["Tokyo"], .complete), .answer(["4"], .complete)])
    #expect(solve.read(board))
    await wait { !solve.isImporting && !solve.isAnswering }
    #expect(provider.requests.count == 4)
    #expect(provider.requests.first?.messages.first?.text.contains("B. 4") == true)
    #expect(solve.batch.answerKey == "1. B. 4\n2. 18\n3. Tokyo\n4. 4")
    #expect(solve.progress.doubleValue == 4)
    pane.pane.refreshStatus()
    #expect(pane.pane.status.level == .hidden)
    #expect(pane.pane.window.isHiddenFromScreenSharing)
    #expect(solve.copyAllButton.isEnabled)
    #expect(solve.exportButton.isEnabled)
    solve.select(0, user: true)
    #expect(solve.questionText.string.hasSuffix("B. 4"))
    #expect(!solve.questionScroll.isHidden)
    #expect(solve.image == nil)
    settle(0.4)
    #expect(solve.dropView.bounds.height >= 160)
    #expect(solve.scroll.bounds.height >= 120)
    try snapshot(pane.pane.window.contentView?.superview, "solve-batch")
    pane.pane.window.setFrame(NSRect(origin: pane.pane.window.frame.origin, size: SolveTool.manifest.window.minimumSize), display: true)
    settle(0.1)
    #expect(solve.scroll.bounds.height >= 65)
    #expect(solve.questionScroll.bounds.height >= 100)
    try snapshot(pane.pane.window.contentView?.superview, "solve-small")

    // A new photo joins the same batch. Nothing is silently resubmitted.
    camera.photo = .success(try testQuestionImage())
    try press(solve.cameraButton)
    try press(solve.takePhotoButton)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 5)
    #expect(solve.batch.items.count == 5)
    #expect(solve.image != nil)
    #expect(!camera.isRunning)
    #expect(solve.batch.items[0].answer == "B. 4")
    try press(solve.clearButton)
    #expect(solve.autoButton.state == .off)
    #expect(solve.batch.items.isEmpty)
    #expect(!solve.exportButton.isEnabled)
    #expect(solve.transcript.string.isEmpty)
}

@MainActor
@Test func solveStopResumeAndCloseCancelTheRunner() async throws {
    let provider = ScriptedProvider(.answer(["Next answer"], .complete))
    provider.enqueue([.answer(["First answer"], .complete), .hanging(["Half"])])
    let (pane, solve) = try makeSolve(provider, FakeCameraSource())
    defer { pane.pane.window.orderOut(nil) }
    solve.load([.text("One?\nTwo?\nThree?")])
    await wait { !solve.isImporting }
    solve.solve()
    await wait { solve.transcript.string == "Half" }
    #expect(solve.isAnswering)
    solve.select(0, user: true)
    #expect(solve.transcript.string == "First answer\n")
    solve.stopAnswer()
    #expect(solve.batch.items.map(\.state) == [.complete, .stopped, .waiting])
    #expect(solve.batch.items[1].answer == "Half")
    #expect(provider.requests.count == 2)
    try press(solve.solveButton)
    await wait { !solve.isAnswering }
    #expect(provider.requests.count == 4)
    #expect(solve.batch.answerKey == "1. First answer\n2. Next answer\n3. Next answer")
    #expect(solve.batch.items.allSatisfy { $0.state == .complete })

    provider.play(.hanging(["Wait"]))
    solve.load([.text("Four?\nFive?")])
    await wait { !solve.isImporting }
    solve.solve()
    await wait { solve.transcript.string == "Wait" }
    solve.deactivate()
    #expect(!solve.isAnswering)
    #expect(provider.requests.count == 5)
    #expect(solve.batch.items.last?.state == .waiting)
    solve.clearQuestion()
    solve.load([.text("AA\nBB")])
    solve.clearQuestion()
    await Task.yield()
    #expect(solve.batch.items.isEmpty)
    #expect(!solve.isImporting)
}

@MainActor
@Test func solvePausesForAccountErrors() async throws {
    let provider = ScriptedProvider(.answer(["OK"], .complete))
    provider.enqueue([.failure(.rateLimited("limit"))])
    let (pane, solve) = try makeSolve(provider, FakeCameraSource())
    defer { pane.pane.window.orderOut(nil) }
    solve.autoButton.state = .on
    solve.load([.text("One?\nTwo?\nThree?")])
    await wait { !solve.isImporting && !solve.isAnswering }
    #expect(provider.requests.count == 1)
    #expect(solve.batch.items.map(\.state) == [.failed, .waiting, .waiting])
    #expect(solve.autoButton.state == .off)
    #expect(solve.transcript.string.contains("limit"))
    #expect(SolveBatch.shouldPause(after: AIError.rejectedKey(provider: "scripted")))
    #expect(SolveBatch.shouldPause(after: AIError.missingKey(provider: "scripted")))
    #expect(!SolveBatch.shouldPause(after: AIError.invalidRequest("")))
}

@Test func solveCSVKeepsColumnsAndQuotesLiteralFormulas() {
    var batch = SolveBatch()
    batch.items = [SolveItem(input: .text("A,\n\"B\""), state: .complete, answer: " =1+2"),
                   SolveItem(input: .text("@task"), state: .failed, notice: "bad, file")]
    let csv = String(decoding: batch.csv, as: UTF8.self)
    #expect(csv.hasPrefix("\u{feff}"))
    #expect(csv.contains("\"A,\n\"\"B\"\"\""))
    #expect(csv.contains("\"' =1+2\""))
    #expect(csv.contains("\"'@task\""))
    #expect(csv.hasSuffix("\"bad, file\"\r\n"))
    #expect(batch.answerKey == "1. =1+2\n2. [\(Strings.batchFailed)] ")
}

@MainActor
private final class TestRegion: ScreenRegionSource {
    var displays = 0
    func captureDisplay(_ completion: @escaping (Result<CGImage, RegionError>) -> Void) {
        displays += 1
        self.completion = completion
    }
    var completion: ((Result<CGImage, RegionError>) -> Void)?
    func select(_ completion: @escaping (Result<CGImage, RegionError>) -> Void) { self.completion = completion }
    func cancel() { completion?(.failure(.cancelled)); completion = nil }
}

@MainActor
@Test func solveRegionGroupAndTranslate() async throws {
    let provider = ScriptedProvider(.answer(["Result"], .complete))
    let service = scratchService()
    service.add(provider)
    service.usage = UsageLedger()
    let region = TestRegion()
    let context = ToolContext(settings: ToolSettings(toolID: "bench-tests-" + UUID().uuidString),
                              surface: HostSurface(placement: .window),
                              ai: ToolAI(service: service, manifest: SolveTool.manifest), screen: region)
    let tool = SolveTool(context: context, camera: FakeCameraSource())
    let root = tool.makeView()
    defer { _ = root; tool.deactivate() }
    #expect(SelectionView.region(from: CGPoint(x: 90, y: 100), to: CGPoint(x: -10, y: 20), in: CGRect(x: 0, y: 0, width: 100, height: 100)) == CGRect(x: 0, y: 20, width: 90, height: 80))
    #expect(SelectionView.region(from: .zero, to: .zero, in: .zero) == nil)
    tool.captureRegion()
    #expect(!tool.regionButton.isEnabled)
    let picture = try testQuestionImage()
    let image = try #require(picture.preview?.cgImage(forProposedRect: nil, context: nil, hints: nil))
    region.completion?(.success(image))
    #expect(tool.batch.items.count == 1)
    #expect(provider.requests.isEmpty)
    tool.setImage(picture)
    tool.table.selectRowIndexes(IndexSet(integersIn: 0...1), byExtendingSelection: false)
    #expect(tool.canGroup)
    try press(tool.groupButton)
    #expect(tool.batch.items.count == 1)
    #expect(tool.batch.items.first?.input.images.count == 2)
    try press(tool.pageButton)
    #expect(tool.image == picture)
    tool.solve()
    await wait { !tool.isAnswering }
    #expect(provider.requests.first?.messages.first?.parts.count == 3)
    #expect(service.usage?.report(days: 1).total.requests == 1)
    tool.clearQuestion()
    tool.modeControl.selectItem(at: 2)
    tool.modeControl.onChange?()
    tool.load([.text("First line.\nSecond line.")])
    await wait { !tool.isImporting }
    #expect(tool.batch.items.count == 1)
    tool.solve()
    await wait { !tool.isAnswering }
    #expect(provider.requests.last?.instructions == WorkbenchActions.all[2].instructions)
    #expect(provider.requests.last?.messages.first?.text.hasSuffix("First line.\nSecond line.") == true)
    tool.clearQuestion()
    tool.captureRegion()
    let late = region.completion
    tool.clearQuestion()
    late?(.success(image))
    #expect(tool.batch.items.isEmpty)
    #expect(provider.requests.count == 2)
}

@MainActor
private final class ScriptedSpeech: LiveSpeechSource {
    var receive: ((SpeechEvent) -> Void)?
    var turns = 0
    var stopped = false
    func start(input: SpeechInput, locale: String, receive: @escaping (SpeechEvent) -> Void) {
        self.receive = receive
        receive(.ready)
    }
    func nextPhrase() { turns += 1 }
    func stop() { stopped = true }
}

@MainActor
@Test func speechTranslatesFinalPhrasesAndDiscardsLateSpeech() async throws {
    let provider = ScriptedProvider(.answer(["今天天气很好。"], .complete))
    let service = scratchService()
    service.add(provider)
    let speech = ScriptedSpeech()
    let pane = PaneController(manifest: VoiceTool.manifest, frame: NSRect(x: 200, y: 200, width: 550, height: 380), ai: service) {
        VoiceTool(context: $0, speech: speech)
    }
    prepare(pane)
    defer { pane.pane.window.orderOut(nil) }
    let voice = try #require(pane.tool as? VoiceTool)
    #expect(!voice.listening)
    #expect(pane.pane.window.isHiddenFromScreenSharing)
    voice.to.selectItem(at: 0)
    voice.toggle()
    speech.receive?(.transcript("The weather", final: false))
    #expect(provider.requests.isEmpty)
    speech.receive?(.transcript("The weather is nice today.", final: true))
    await wait { !voice.isAnswering }
    #expect(provider.requests.count == 1)
    #expect(provider.requests.first?.messages.first?.text == "The weather is nice today.")
    #expect(voice.output.string.contains("今天天气很好。"))
    #expect(speech.turns == 1)
    settle(0.15)
    try snapshot(pane.pane.window.contentView?.superview, "voice")
    pane.setEnabled(false)
    #expect(pane.currentTool == nil)
    pane.setEnabled(true)
    #expect(pane.currentTool === voice)
    speech.receive?(.transcript("Late", final: true))
    #expect(!voice.listening)
    #expect(speech.stopped)
    #expect(provider.requests.count == 1)
    let interview = InterviewTool(context: ToolContext(settings: ToolSettings(toolID: "interview"),
                                                       surface: HostSurface(placement: .window),
                                                       ai: ToolAI(service: service, manifest: InterviewTool.manifest)), speech: ScriptedSpeech())
    interview.background.stringValue = "Support engineer"
    interview.prompt.stringValue = "Tell me about yourself"
    interview.send()
    await wait { !interview.isAnswering }
    #expect(provider.requests.last?.messages.first?.text.contains("Support engineer") == true)
    #expect(provider.requests.last?.instructions?.contains("interview") == true)
    #expect(provider.requests.last?.messages.count == 1)
    #expect(!interview.listening)
}

@MainActor
@Test func catalogInstallsTemplatesPersistsAndRefreshesIsland() async throws {
    let suite = "offair-catalog-tests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let registry = ToolRegistry()
    for type in BuiltInTools.registry.tools { try registry.register(type) }
    let catalog = PluginCatalog(registry: registry, defaults: defaults)
    let service = scratchService()
    service.add(ScriptedProvider(.answer(["OK"], .complete)))
    let island = IslandController(geometry: notched, size: .small, registry: registry, ai: service)
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.show()
    defer { island.pane.window.orderOut(nil) }
    catalog.changed = { [weak island] in island?.refreshTools() }
    island.showTool("interview")
    island.setPinned(true)
    settle(0.4)
    #expect(island.currentToolID == "interview")
    #expect(island.pane.window.isHiddenFromScreenSharing)
    try snapshot(island.pane.window.contentView, "interview-island")
    catalog.toggle("interview")
    #expect(island.currentToolID == "note")
    #expect(!island.tools.contains { $0.id == "interview" })
    catalog.toggle("interview")
    #expect(island.tools.contains { $0.id == "interview" })
    let json = Data(#"{"id":"check","title":"Check","description":"Review","instruction":"Read this"}"#.utf8)
    let task = try TaskPlugin.decode(json)
    catalog.install(task)
    catalog.install(task)
    #expect(catalog.tasks == [task])
    #expect(PluginCatalog(registry: registry, defaults: defaults).tasks == [task])
    catalog.remove("check")
    #expect(catalog.tasks.isEmpty)
    #expect(throws: (any Error).self) { try TaskPlugin.decode(Data("{}".utf8)) }
    let store = PaneController(manifest: PluginStoreTool.manifest, frame: NSRect(origin: NSPoint(x: 220, y: 160), size: PluginStoreTool.manifest.window.defaultSize), ai: service) {
        PluginStoreTool(context: $0, catalog: catalog)
    }
    prepare(store)
    defer { store.pane.window.orderOut(nil) }
    #expect(store.pane.window.isHiddenFromScreenSharing)
    try snapshot(store.pane.window.contentView?.superview, "store")
    let ledger = UsageLedger()
    ledger.setRate(.init(input: 1, output: 4, read: 0.1, write: 1), for: UsageLedger.key(provider: "test", model: "demo"))
    for i in 0..<30 {
        let date = Calendar.current.date(byAdding: .day, value: -i, to: Date())!
        ledger.record(provider: "test", model: "demo", at: date,
                      finish: AIFinish(reason: .complete, inputTokens: 100 + (31 - i) * 480, outputTokens: 50 + (i * 11 % 8) * 760, cacheReadTokens: 8100, cacheWriteTokens: 0))
    }
    let reader = MacUsageReader()
    reader.load = { sampleUsage() }
    let meter = PaneController(manifest: UsageTool.manifest, frame: NSRect(origin: NSPoint(x: 220, y: 160), size: UsageTool.manifest.window.defaultSize), ai: service) { _ in UsageTool(ledger: ledger, reader: reader) }
    meter.activateTool()
    await wait { reader.snapshot != nil }
    prepare(meter)
    defer { meter.pane.window.orderOut(nil) }
    #expect(meter.pane.window.isHiddenFromScreenSharing)
    try snapshot(meter.pane.window.contentView?.superview, "usage")
}

@MainActor
@Test func workspaceReusesOneWindowAndKeepsToolState() throws {
    _ = NSApplication.shared
    let suite = "offair-workspace-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let registry = ToolRegistry()
    for type in BuiltInTools.registry.tools { try registry.register(type) }
    let catalog = PluginCatalog(registry: registry, defaults: defaults)
    let ai = scratchService()
    ai.add(ScriptedProvider(.answer(["OK"], .complete)))
    let workspace = Workspace(catalog: catalog, ai: ai, frame: NSRect(origin: NSPoint(x: 180, y: 140), size: Workspace.defaultSize))
    catalog.changed = { [weak workspace] in workspace?.refresh() }
    catalog.launch = { [weak workspace] page, _ in workspace?.show(page) }
    let host = workspace.pane
    // Launching Web from the island installs its toolbar before the first window is ordered in.
    #expect(workspace.show(.tool("web")))
    #expect(host.pane.window.toolbar?.items.contains { $0.itemIdentifier.rawValue == "offair.address" } == true)
    workspace.goBack()
    #expect(workspace.current == .store)
    prepare(host)
    host.activateTool()
    defer { host.pane.close() }
    let original = host.pane.window
    let store = host.tool
    let frame = original.frame
    try snapshot(original.contentView?.superview, "workspace-store")
    catalog.launch?(.tool("note"), .window)
    host.setText("Meet at 10")
    let note = try #require(host.textView)
    #expect(workspace.show(.usage))
    #expect(original === host.pane.window)
    #expect(host.tool is UsageTool)
    #expect(note.window == nil)
    #expect(workspace.show(.settings))
    #expect(host.tool is SettingsTool)
    settle(0.1)
    try snapshot(original.contentView?.superview, "workspace-settings")
    workspace.goBack()
    #expect(host.tool is UsageTool)
    workspace.goBack()
    #expect(host.textView === note)
    #expect(note.string == "Meet at 10")
    #expect(workspace.show(.tool("web")))
    let web = try #require(host.webView)
    settle(0.15)
    try snapshot(original.contentView?.superview, "workspace-web")
    #expect(original.toolbar?.items.contains { $0.itemIdentifier.rawValue == "offair.address" } == true)
    #expect(workspace.show(.store))
    #expect(store === host.tool)
    #expect(original.toolbar?.items.contains { $0.itemIdentifier.rawValue == "offair.address" } == false)
    #expect(workspace.show(.tool("web")))
    #expect(host.webView === web)
    #expect(original.toolbar?.items.filter { $0.itemIdentifier.rawValue == "offair.address" }.count == 1)
    #expect(workspace.show(.tool("solve")))
    let workbench = try #require(host.tool as? SolveTool)
    workbench.noteField.stringValue = "Use short answers"
    settle(0.1)
    try snapshot(original.contentView?.superview, "workspace-workbench")
    let plugin = try #require(PluginCatalog.suggestions.first)
    catalog.install(plugin)
    catalog.launch?(.template(plugin.id), .window)
    let template = try #require(host.tool as? SolveTool)
    #expect(template !== workbench && template.modeControl.titleOfSelectedItem == plugin.title)
    #expect(workspace.show(.tool("solve")))
    #expect(host.tool === workbench && workbench.noteField.stringValue == "Use short answers")
    catalog.toggle("solve")
    #expect(host.tool === store)
    #expect(!workspace.show(.tool("solve")))
    #expect(!workspace.show(.template(plugin.id)))
    catalog.toggle("solve")
    #expect(workspace.show(.template(plugin.id)))
    #expect(host.tool === template)
    catalog.remove(plugin.id)
    #expect(host.tool === store)
    #expect(original === host.pane.window)
    #expect(original.frame == frame)
    #expect(!original.isKeyWindow)
    host.setProtected(false)
    #expect(!host.pane.isProtected)
    #expect(workspace.show(.settings))
    settle(0.2)
    #expect(host.pane.isProtected)
    #expect(host.pane.window.isHiddenFromScreenSharing)
    #expect(workspace.show(.tool("note")))
    #expect(host.textView === note && note.string == "Meet at 10")
}

@MainActor
@Test func solveDeleteWhileStreamingKeepsTheOtherJobs() async throws {
    let provider = ScriptedProvider(.answer(["Final"], .complete))
    provider.enqueue([.answer(["First"], .complete), .hanging(["Partial"])])
    let (pane, tool) = try makeSolve(provider, FakeCameraSource())
    defer { pane.pane.window.orderOut(nil) }
    tool.load([.text("One?\nTwo?\nWrong?\nFour?")])
    await wait { !tool.isImporting }
    tool.solve()
    await wait { tool.transcript.string == "Partial" }
    #expect(tool.removeButton.isEnabled)
    tool.table.selectRowIndexes(IndexSet([0, 2]), byExtendingSelection: false)
    let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                              windowNumber: pane.pane.window.windowNumber, context: nil,
                                              characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
                                              isARepeat: false, keyCode: 51))
    tool.table.keyDown(with: event)
    #expect(tool.batch.items.map(\.input.title) == ["Two?", "Four?"])
    #expect(tool.batch.items.first?.answer == "Partial")
    #expect(tool.isAnswering)
    tool.select(0)
    try press(tool.removeButton)
    await wait { !tool.isAnswering }
    #expect(provider.requests.count == 3)
    #expect(provider.requests.last?.messages.first?.text.contains("Four?") == true)
    #expect(tool.batch.answerKey == "1. Final")
    #expect(tool.transcript.string == "Final\n")
    try press(tool.removeButton)
    #expect(tool.selectedIndex == nil && tool.batch.items.isEmpty)
}

/// Hold the first stream open so a new screenshot and a model switch can arrive in flight.
private final class CaptureTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [String] = []
    private var first: AsyncThrowingStream<Data, Error>.Continuation?
    var models: [String] { lock.withLock { sent } }
    private let final = Data("data: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\",\"usage\":{\"input_tokens\":5,\"output_tokens\":1}}}\n\n".utf8)

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let json = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        let stream = AsyncThrowingStream<Data, Error> { continuation in
            let hold = lock.withLock {
                sent.append(json?["model"] as? String ?? "")
                if sent.count == 1 { first = continuation; return true }
                return false
            }
            continuation.yield(Data("data: {\"type\":\"response.output_text.delta\",\"delta\":\"4\"}\n\n".utf8))
            if !hold { continuation.yield(final); continuation.finish() }
        }
        return HTTPReply(status: 200, body: stream)
    }

    func finish() {
        let pending = lock.withLock { first }
        pending?.yield(final)
        pending?.finish()
    }
}

@MainActor
@Test func solveGlobalCaptureAndLiveModelChoice() async throws {
    _ = NSApplication.shared
    let service = scratchService()
    let transport = CaptureTransport()
    service.addAPIProviders(secrets: InMemorySecretStore([OpenAIProvider.keyAccount: "sk-test"]), transport: transport)
    service.usage = UsageLedger()
    let registry = ToolRegistry()
    for type in BuiltInTools.registry.tools { try registry.register(type) }
    let app = AppDelegate(show: nil, registry: registry, ai: service)
    let island = app.openIsland()
    island.pane.window.alphaValue = 0
    island.pane.window.ignoresMouseEvents = true
    island.pointerLocation = { NSPoint(x: -500, y: -500) }
    let screen = TestRegion()
    island.makeScreenSource = { screen }
    island.usageReader.load = { sampleUsage() }
    defer { island.setExpanded(false, animated: false); island.pane.window.orderOut(nil) }
    let img = try #require(testQuestionImage().preview?.cgImage(forProposedRect: nil, context: nil, hints: nil))
    let shortcuts = CaptureShortcuts { app.capture($0) }
    #expect(!island.isExpanded)
    shortcuts.handle(.region, pressed: true)
    shortcuts.handle(.region, pressed: false)
    #expect(island.isExpanded && app.panes.isEmpty)
    let solve = try #require(island.currentTool as? SolveTool)
    screen.completion?(.failure(.cancelled))
    settle(0.4)
    try snapshot(island.pane.window.contentView, "capture-ready")
    #expect(solve.modelControl.itemArray.compactMap { $0.representedObject as? String } == OpenAIProvider.suggestedModels)
    solve.captureRegion()
    screen.completion?(.success(img))
    #expect(transport.models.isEmpty)
    #expect(solve.batch.items.count == 1)
    island.setExpanded(false, animated: false)
    shortcuts.handle(.display, pressed: true)
    screen.completion?(.success(img))
    shortcuts.handle(.display, pressed: true)
    shortcuts.handle(.display, pressed: false)
    #expect(screen.displays == 1)
    await wait { solve.transcript.string == "4" }
    #expect(solve.modelControl.isEnabled)
    #expect(solve.isAnswering)
    #expect(solve.autoButton.state == .off)
    try press(solve.displayButton)
    screen.completion?(.success(img))
    let other = "gpt-6-luna"
    solve.modelControl.selectItem(at: solve.modelControl.indexOfItem(withRepresentedObject: other))
    solve.modelControl.onChange?()
    #expect(solve.answerLabel.stringValue.contains("GPT-6.3 Astra"))
    try press(solve.displayButton)
    screen.completion?(.success(img))
    #expect(solve.answerLabel.stringValue.contains("GPT-6 Luna"))
    #expect(transport.models.count == 1)
    transport.finish()
    await wait { !solve.isAnswering }
    #expect(transport.models == [OpenAIProvider.defaultModel, OpenAIProvider.defaultModel, other])
    #expect(service.current?.model == OpenAIProvider.defaultModel)
    #expect(service.usage?.rows.count == 2)
    #expect(solve.batch.items.map(\.state) == [.waiting, .complete, .complete, .complete])
    #expect(solve.queueMenu().numberOfItems == 4)
    settle(0.3)
    try snapshot(island.pane.window.contentView, "capture-answered")
    island.setSize(.small)
    settle(0.15)
    try snapshot(island.pane.window.contentView, "capture-small")
    island.setSize(.medium)
    let entry = try #require(solve.queueMenu().items.first)
    #expect(NSApp.sendAction(try #require(entry.action), to: entry.target, from: entry))
    #expect(solve.selectedIndex == 0)
    try press(solve.removeButton)
    #expect(solve.batch.items.count == 3)
    #expect(solve.batch.items.allSatisfy { $0.state == .complete })
    solve.captureDisplay()
    let late = screen.completion
    solve.clearQuestion()
    late?(.success(img))
    #expect(solve.batch.items.isEmpty && transport.models.count == 3)
    solve.captureDisplay()
    screen.completion?(.failure(.permission))
    #expect(solve.feedback.stringValue == Strings.taskPermission)
    #expect(solve.displayButton.isEnabled)

    island.showPalette(.island)
    let usage = try #require(island.palette?.subviews.compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "usage" })
    try press(usage)
    #expect(island.palette == nil && island.currentToolID == "usage")
    #expect((island.currentTool as? UsageTool)?.compact == true)
    #expect(app.panes.isEmpty && !island.pane.window.isKeyWindow)
    await wait { island.usageReader.snapshot != nil }
    #expect(island.usageReader.snapshot?.rows.count == 30)
    settle(0.3)
    try snapshot(island.pane.window.contentView, "usage-island")
    #expect(island.currentTool is UsageTool)
    island.usageReader.showOffAir = true
    settle(0.2)
    try snapshot(island.pane.window.contentView, "offair-usage-island")
    island.goBack()
    #expect(island.currentTool === solve)
    island.showPalette(.island)
    let storeButton = try #require(island.palette?.subviews.compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "store" })
    try press(storeButton)
    settle(0.3)
    try snapshot(island.pane.window.contentView, "store-island")
    let store = try #require(island.currentTool as? PluginStoreTool)
    store.catalog.launch?(.tool("solve"), .island)
    #expect(island.currentTool === solve)
    app.showAISettings()
    settle(0.2)
    try snapshot(island.pane.window.contentView, "settings-island")
    #expect(island.currentTool is SettingsTool)
    island.goBack()
    #expect(island.currentTool === solve && app.panes.isEmpty)
    #expect(island.pane.window.isHiddenFromScreenSharing)
}
