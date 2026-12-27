import CoreGraphics

public enum RegionError: Error {
    case permission, unavailable, capture, cancelled
}

/// One explicit selection at a time. The host supplies this to tools declaring .screenCapture.
/// The tool receives only the selected pixels. No file or general pasteboard is involved.
@MainActor
public protocol ScreenRegionSource: AnyObject {
    func select(_ completion: @escaping (Result<CGImage, RegionError>) -> Void)
    func cancel()
}
