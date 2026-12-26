import AppKit
import AVFoundation

/// Why the camera could not give a picture.
enum CameraFailure: Error, Equatable {
    case unavailable
    case notAuthorized
    case failed(String)
    case noPicture
}

/// A camera for the Question Helper. The real one starts only when the user asks for it.
@MainActor
protocol CameraSource: AnyObject {
    var previewView: NSView { get }
    var isRunning: Bool { get }
    func start(completion: @escaping (Result<Void, CameraFailure>) -> Void)
    func capture(completion: @escaping (Result<QuestionImage, CameraFailure>) -> Void)
    func stop()
}

/// The session and its photo output, used from one serial queue. AVFoundation's objects are not Sendable,
/// so they are reached through this box rather than captured directly by the queue's closures.
private final class CameraSession: @unchecked Sendable {
    let session = AVCaptureSession()
    let output = AVCapturePhotoOutput()
    let queue = DispatchQueue(label: "offair.camera.session")
}

/// The Mac's camera, through AVFoundation. It is only started when the user asks for it.
@MainActor
final class AVCameraSource: NSObject, CameraSource {
    private let box = CameraSession()
    private let previewLayer: AVCaptureVideoPreviewLayer
    let previewView: NSView
    private(set) var isRunning = false
    private var isWaitingForAccess = false
    private var isStarting = false
    private var isCapturing = false
    private var generation = 0
    private var photoDelegate: PhotoCaptureDelegate?

    override init() {
        previewLayer = AVCaptureVideoPreviewLayer(session: box.session)
        previewView = CameraPreviewView(layer: previewLayer)
        super.init()
    }

    func start(completion: @escaping (Result<Void, CameraFailure>) -> Void) {
        if isRunning { completion(.success(())); return }
        if isStarting || isWaitingForAccess { completion(.failure(.failed(""))); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart(completion)
        case .notDetermined:
            isWaitingForAccess = true
            generation += 1
            let token = generation
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        // A stop while the system asks cancels this start; its answer is then dropped.
                        guard let self, self.generation == token else { return }
                        self.isWaitingForAccess = false
                        if granted {
                            self.configureAndStart(completion)
                        } else {
                            completion(.failure(.notAuthorized))
                        }
                    }
                }
            }
        case .denied, .restricted:
            completion(.failure(.notAuthorized))
        @unknown default:
            completion(.failure(.notAuthorized))
        }
    }

    private func configureAndStart(_ completion: @escaping (Result<Void, CameraFailure>) -> Void) {
        isStarting = true
        generation += 1
        let token = generation
        let box = self.box
        box.queue.async { [weak self] in
            let session = box.session
            let output = box.output
            func fail(_ failure: CameraFailure) {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.generation == token else { return }
                        self.isStarting = false
                        completion(.failure(failure))
                    }
                }
            }
            if session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(for: .video) else {
                    fail(.unavailable)
                    return
                }
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    session.beginConfiguration()
                    session.sessionPreset = .photo
                    guard session.canAddInput(input), session.canAddOutput(output) else {
                        session.commitConfiguration()
                        fail(.failed(""))
                        return
                    }
                    session.addInput(input)
                    session.addOutput(output)
                    session.commitConfiguration()
                } catch {
                    fail(.failed(error.localizedDescription))
                    return
                }
            }
            session.startRunning()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == token else { return }
                    self.isStarting = false
                    self.isRunning = true
                    completion(.success(()))
                }
            }
        }
    }

    func capture(completion: @escaping (Result<QuestionImage, CameraFailure>) -> Void) {
        guard isRunning else { completion(.failure(.unavailable)); return }
        guard !isCapturing else { completion(.failure(.failed(""))); return }
        isCapturing = true
        let token = generation
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        let delegate = PhotoCaptureDelegate { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == token else { return }
                    self.isCapturing = false
                    self.photoDelegate = nil
                    completion(result)
                }
            }
        }
        photoDelegate = delegate
        box.output.capturePhoto(with: settings, delegate: delegate)
    }

    func stop() {
        guard isRunning || isWaitingForAccess || isStarting else { return }
        generation += 1
        isRunning = false
        isWaitingForAccess = false
        isStarting = false
        isCapturing = false
        let box = self.box
        box.queue.async { box.session.stopRunning() }
    }
}

/// Shows the live picture of the camera.
private final class CameraPreviewView: NSView {
    private let previewLayer: AVCaptureVideoPreviewLayer

    init(layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        super.init(frame: .zero)
        wantsLayer = true
        self.layer = previewLayer
        previewLayer.videoGravity = .resizeAspect
        previewLayer.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }
}

/// Gets the picture out of one photo.
private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Result<QuestionImage, CameraFailure>) -> Void

    init(completion: @escaping (Result<QuestionImage, CameraFailure>) -> Void) {
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            completion(.failure(.failed(error.localizedDescription)))
        } else if let data = photo.fileDataRepresentation(), let image = QuestionImage.normalized(from: data) {
            completion(.success(image))
        } else {
            completion(.failure(.noPicture))
        }
    }
}
