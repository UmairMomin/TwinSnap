import AppKit
import ApplicationServices

/// A window on the current Space, as the window server sees it (top-left origin, same as Accessibility).
struct ScreenWindow {
    let pid: pid_t
    let frame: CGRect
}

extension AXUIElement {
    func value(_ attribute: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, attribute as CFString, &out) == .success ? out : nil
    }

    var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }

    var frame: CGRect? {
        guard let p = value(kAXPositionAttribute), let s = value(kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &origin)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    var title: String { value(kAXTitleAttribute) as? String ?? "" }
    var isStandardWindow: Bool { value(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }

    var isFullScreen: Bool { value("AXFullScreen") as? Bool == true }

    /// Only a destroyed window counts as dead; a busy or slow app does not.
    var isDead: Bool {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, kAXRoleAttribute as CFString, &out) == .invalidUIElement
    }
}

/// Front to back.
func screenWindows() -> [ScreenWindow] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { info in
        guard info[kCGWindowLayer as String] as? Int == 0,
              info[kCGWindowAlpha as String] as? Double != 0,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return ScreenWindow(pid: pid, frame: frame)
    }
}

// shortcut: matched by app and frame, so two same-app windows with identical frames are ambiguous;
// use _AXUIElementGetWindow (private) if that ever matters.
func sameWindow(_ entry: ScreenWindow, pid: pid_t, frame: CGRect) -> Bool {
    entry.pid == pid
        && abs(entry.frame.minX - frame.minX) < 2 && abs(entry.frame.minY - frame.minY) < 2
        && abs(entry.frame.width - frame.width) < 2 && abs(entry.frame.height - frame.height) < 2
}

func display(of frame: CGRect) -> CGDirectDisplayID {
    var id: CGDirectDisplayID = 0
    var count: UInt32 = 0
    CGGetDisplaysWithPoint(CGPoint(x: frame.midX, y: frame.midY), 1, &id, &count)
    return id
}

/// TwinSnap's own window counts for switching, but is never paired.
func focusedWindow(includingOwn: Bool = false) -> AXUIElement? {
    guard let app = NSWorkspace.shared.frontmostApplication,
          includingOwn || app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
          let window = AXUIElementCreateApplication(app.processIdentifier).value(kAXFocusedWindowAttribute)
    else { return nil }
    return (window as! AXUIElement)
}

/// The Accessibility window behind a window server entry, if it is a standard one.
private func axWindow(for entry: ScreenWindow) -> AXUIElement? {
    guard entry.pid != ProcessInfo.processInfo.processIdentifier else { return nil }
    let windows = AXUIElementCreateApplication(entry.pid).value(kAXWindowsAttribute) as? [AXUIElement] ?? []
    return windows.first { w in
        w.isStandardWindow && w.frame.map { sameWindow(entry, pid: entry.pid, frame: $0) } == true
    }
}

/// The front-most other standard window on the same screen as `window`.
func frontmostNeighbour(of window: AXUIElement) -> AXUIElement? {
    guard let frame = window.frame else { return nil }
    let screen = display(of: frame)
    for entry in screenWindows()
    where display(of: entry.frame) == screen && !sameWindow(entry, pid: window.pid, frame: frame) {
        if let match = axWindow(for: entry), match != window { return match }
    }
    return nil
}

/// Every standard window of every regular app, on-screen ones front to back, then minimised and hidden.
// shortcut: windows on other Spaces or in full screen are often not reported by Accessibility.
func allWindows() -> [AXUIElement] {
    let onScreen = screenWindows()
    let windows = NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular }
        .flatMap { AXUIElementCreateApplication($0.processIdentifier).value(kAXWindowsAttribute) as? [AXUIElement] ?? [] }
        .filter(\.isStandardWindow)
    return windows.enumerated()
        .map { index, window in
            let depth = window.frame.flatMap { frame in
                onScreen.firstIndex { sameWindow($0, pid: window.pid, frame: frame) }
            }
            return (depth ?? Int.max, index, window)
        }
        .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        .map(\.2)
}

/// The screen area not taken by the menu bar or Dock, with a top-left origin.
private func usableArea(of id: CGDirectDisplayID) -> CGRect? {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    guard let primary = NSScreen.screens.first,
          let screen = NSScreen.screens.first(where: { $0.deviceDescription[key] as? CGDirectDisplayID == id })
    else { return nil }
    let v = screen.visibleFrame
    return CGRect(x: v.minX, y: primary.frame.maxY - v.maxY, width: v.width, height: v.height)
}

/// True while both windows are still laid out as a split.
func areSplit(_ a: AXUIElement, _ b: AXUIElement) -> Bool {
    guard let fa = a.frame, let fb = b.frame, !a.isFullScreen, !b.isFullScreen,
          display(of: fa) == display(of: fb), let area = usableArea(of: display(of: fa))
    else { return false }
    return isSplit(fa, fb, in: area)
}

/// The front-most uncovered window that forms a split with `window`, skipping those `allowed` rejects.
func splitPartner(of window: AXUIElement, allowed: (AXUIElement) -> Bool) -> AXUIElement? {
    guard window.isStandardWindow, !window.isFullScreen, let frame = window.frame,
          let area = usableArea(of: display(of: frame))
    else { return nil }
    let windows = screenWindows()
    let isOwn = { sameWindow($0, pid: window.pid, frame: frame) }
    guard windows.contains(where: isOwn) else { return nil }
    for (index, entry) in windows.enumerated() where !isOwn(entry) && isSplit(frame, entry.frame, in: area) {
        // A window buried under others is not part of what the user sees as a split.
        let covered = windows[..<index].contains {
            !isOwn($0) && covers($0.frame, entry.frame)
        }
        if !covered, let match = axWindow(for: entry), match != window, !match.isFullScreen, allowed(match) {
            return match
        }
    }
    return nil
}

/// Reports focus changes, window moves or resizes, and minimising.
final class WindowWatcher {
    var onFocusChange: () -> Void = {}
    var onMove: (AXUIElement) -> Void = { _ in }
    var onMinimize: (AXUIElement) -> Void = { _ in }
    private var observers: [pid_t: AXObserver] = [:]

    init() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
            [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.watch(app.processIdentifier)
                // A just-launched app may not answer yet.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.watch(app.processIdentifier) }
            }
            self?.onFocusChange()
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
            [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.observers[app.processIdentifier] = nil
            }
        }
    }

    func watchRunningApps() {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            watch(app.processIdentifier)
        }
    }

    private func watch(_ pid: pid_t) {
        guard observers[pid] == nil, pid != ProcessInfo.processInfo.processIdentifier else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, context in
            let watcher = Unmanaged<WindowWatcher>.fromOpaque(context!).takeUnretainedValue()
            switch notification as String {
            case kAXFocusedWindowChangedNotification: watcher.onFocusChange()
            case kAXWindowMiniaturizedNotification: watcher.onMinimize(element)
            default: watcher.onMove(element)
            }
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return }
        let app = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXFocusedWindowChangedNotification, kAXWindowMovedNotification,
                     kAXWindowResizedNotification, kAXWindowMiniaturizedNotification] {
            let error = AXObserverAddNotification(observer, app, name as CFString, context)
            // Dropping the observer removes anything already added; the next activation retries.
            guard error == .success else {
                NSLog("TwinSnap: cannot watch pid %d (AX error %d)", pid, error.rawValue)
                return
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }
}
