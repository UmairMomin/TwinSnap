import Foundation

/// Turns macOS's own Command+Tab and Command+Shift+Tab off or back on, using a private call.
/// The change outlives the process, so whoever turns it off must turn it back on.
/// False if this macOS no longer has the call.
@discardableResult
func setNativeCommandTab(enabled: Bool) -> Bool {
    typealias SetHotKey = @convention(c) (Int32, Bool) -> Int32
    // Looked up at run time, so a macOS update that removes it cannot stop the app from launching.
    guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
          let symbol = dlsym(library, "CGSSetSymbolicHotKeyEnabled")
    else { return false }
    let set = unsafeBitCast(symbol, to: SetHotKey.self)
    return [1, 2].allSatisfy { set($0, enabled) == 0 }  // 1: Command+Tab, 2: Command+Shift+Tab
}
