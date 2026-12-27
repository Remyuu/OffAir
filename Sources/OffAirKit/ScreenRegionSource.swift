import CoreGraphics

public enum RegionError: Error {
    case permission, unavailable, capture, cancelled
}

/// One user-triggered capture at a time. The host supplies this to tools declaring .screenCapture.
/// The tool receives only the selected region or the single display under the pointer. No file or general pasteboard is involved.
@MainActor
public protocol ScreenRegionSource: AnyObject {
    func select(_ completion: @escaping (Result<CGImage, RegionError>) -> Void)
    func captureDisplay(_ completion: @escaping (Result<CGImage, RegionError>) -> Void)
    func cancel()
}

public extension ScreenRegionSource {
    /// Existing hosts that only support area selection must opt in to whole-display capture.
    func captureDisplay(_ completion: @escaping (Result<CGImage, RegionError>) -> Void) {
        completion(.failure(.unavailable))
    }
}
