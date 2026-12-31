import AppKit
import ApplicationServices

/// Restores `window` and puts it on top within its own app, without activating the app.
private func prepare(_ window: AXUIElement) {
    NSRunningApplication(processIdentifier: window.pid)?.unhide()
    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    AXUIElementPerformAction(window, kAXRaiseAction as CFString)
}

private func makeFrontmost(_ pid: pid_t) {
    let app = AXUIElementCreateApplication(pid)
    let error = AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    if error != .success { NSLog("TwinSnap: cannot activate pid %d (AX error %d)", pid, error.rawValue) }
}

/// Brings a pair forward using only public Accessibility calls.
final class Raiser {
    private var busy = false
    private var turn = 0

    /// Keeps `focused` on top and brings `partner` up directly behind it.
    func raise(_ partner: AXUIElement, behind focused: AXUIElement) {
        guard !busy, needsRaise(partner, focused: focused) else { return }
        busy = true
        AXUIElementPerformAction(partner, kAXRaiseAction as CFString)
        activate(focused, over: partner)
    }

    /// Brings up a switcher choice, the window getting focus last so it arrives on top.
    func bring(_ group: [AXUIElement]) {
        guard let focused = group.first else { return }
        busy = true  // our own focus events must not raise the partner again
        group.reversed().forEach(prepare)  // the slow calls, before anything visible
        activate(focused, over: group.count == 2 ? group[1] : nil)
    }

    /// Sends the partner's activation, then the chosen window's, without waiting to see the first one land.
    private func activate(_ focused: AXUIElement, over partner: AXUIElement?) {
        turn += 1
        let current = turn
        // Tune without rebuilding: defaults write com.umairmomin.TwinSnap raiseDelay -float 0.02
        let delay = UserDefaults.standard.object(forKey: "raiseDelay") as? Double ?? 0.005
        let chosen = {
            makeFrontmost(focused.pid)
            AXUIElementPerformAction(focused, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(focused, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        // Ignore the focus events caused by these steps.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            if current == turn { busy = false }
        }
        guard let partner, partner.pid != focused.pid else { return chosen() }
        makeFrontmost(partner.pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: chosen)

        // Now and then a request is lost or lands out of order. Repair it quickly.
        for wait in [0.1, 0.22] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in
                guard current == turn else { return }
                let covered = needsRaise(partner, focused: focused)
                let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
                guard covered || front != focused.pid else { return }
                if covered {
                    makeFrontmost(partner.pid)
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: chosen)
                } else {
                    chosen()
                }
            }
        }
    }

    /// False when the partner is off screen (minimised, hidden, other Space) or already fully visible.
    private func needsRaise(_ partner: AXUIElement, focused: AXUIElement) -> Bool {
        guard let partnerFrame = partner.frame, let focusedFrame = focused.frame else { return false }
        let windows = screenWindows()
        guard let p = windows.firstIndex(where: { sameWindow($0, pid: partner.pid, frame: partnerFrame) })
        else { return false }
        return windows[..<p].contains {
            !sameWindow($0, pid: focused.pid, frame: focusedFrame) && covers($0.frame, partnerFrame)
        }
    }
}
