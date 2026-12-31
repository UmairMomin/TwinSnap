import AppKit
import ApplicationServices
import ScreenCaptureKit

/// The window server's id for an Accessibility window. Private call, looked up at run time.
func windowID(of window: AXUIElement) -> CGWindowID? {
    typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
    var id: CGWindowID = 0
    return unsafeBitCast(symbol, to: GetWindow.self)(window, &id) == .success ? id : nil
}

/// Window previews. The last good one is kept, as minimised and hidden windows often cannot be captured.
final class Thumbnails {
    private var cache: [CGWindowID: CGImage] = [:]  // main thread only

    func cached(_ id: CGWindowID) -> CGImage? { cache[id] }

    /// Captures each window and reports on the main thread. Does nothing without Screen Recording access.
    func refresh(_ ids: Set<CGWindowID>, update: @escaping (CGWindowID, CGImage) -> Void) {
        cache = cache.filter { ids.contains($0.key) }
        guard CGPreflightScreenCaptureAccess() else { return }
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            else { return }
            for window in content.windows where ids.contains(window.windowID) {
                Task {
                    let size = window.frame.size
                    guard size.width > 0, size.height > 0 else { return }
                    let scale = min(480 / size.width, 320 / size.height, 1)
                    let config = SCStreamConfiguration()
                    config.width = max(1, Int(size.width * scale))
                    config.height = max(1, Int(size.height * scale))
                    config.showsCursor = false
                    config.ignoreShadowsSingleWindow = true
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    guard let image = try? await SCScreenshotManager.captureImage(
                        contentFilter: filter, configuration: config) else { return }
                    await MainActor.run {
                        self.cache[window.windowID] = image
                        update(window.windowID, image)
                    }
                }
            }
        }
    }
}
