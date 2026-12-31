import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@main
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var pairing = Pairing<AXUIElement>()
    private let watcher = WindowWatcher()
    private let raiser = Raiser()
    private var statusItem: NSStatusItem!
    private var pending: DispatchWorkItem?
    private var hotKeyWorks = false
    private var switcherWorks = false
    private var shortcutKeys: [EventHotKeyRef] = []
    private var keyMonitor: Any?
    private let switcher = Switcher()
    private let thumbnails = Thumbnails()
    private var recent: [AXUIElement] = []  // most recently focused first
    private var commandTabKeys: [EventHotKeyRef] = []
    private var signalSources: [DispatchSourceSignal] = []
    private let settings = SettingsModel()
    private var settingsWindow: NSWindow?
    private var showPreviews: Bool {
        // Unset: on for anyone who already granted Screen Recording, so nobody new is asked for it.
        get { UserDefaults.standard.object(forKey: "showPreviews") as? Bool ?? CGPreflightScreenCaptureAccess() }
        set { UserDefaults.standard.set(newValue, forKey: "showPreviews") }
    }
    private var useCommandTab: Bool {
        get { UserDefaults.standard.bool(forKey: "useCommandTab") }
        set { UserDefaults.standard.set(newValue, forKey: "useCommandTab") }
    }
    private var moved: Set<AXUIElement> = []
    private var pendingMoves: DispatchWorkItem?
    private var autoPair: Bool {
        get { UserDefaults.standard.bool(forKey: "autoPair") }  // off until switched on
        set { UserDefaults.standard.set(newValue, forKey: "autoPair") }
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Logo.menuBar
        statusItem.button?.imagePosition = .imageLeading
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self

        // An unresponsive app must not freeze TwinSnap.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)

        watcher.onFocusChange = { [weak self] in self?.focusChanged() }
        watcher.onMove = { [weak self] window in
            guard let self else { return }
            moved.insert(window)
            movesSettled()
        }
        watcher.onMinimize = { [weak self] window in
            guard let self else { return }
            moved.remove(window)
            if pairing.partner(of: window) != nil {
                pairing.unpair(window)
                flash("Unpaired")
            }
        }
        watcher.watchRunningApps()
        registerShortcuts()
        applyCommandTab()

        // A plain kill or Ctrl+C must still give Command+Tab back.
        // shortcut: a crash or force quit cannot; relaunching and unticking the setting restores it.
        signalSources = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            return source
        }

        // Built in code, so Command+W and Command+Q need adding by hand.
        let file = NSMenu()
        file.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        file.addItem(NSMenuItem(title: "Quit TwinSnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let main = NSMenu()
        main.addItem(NSMenuItem())
        main.items[0].submenu = file
        NSApp.mainMenu = main

        // On from the first run; the user can switch it off in the window.
        if !UserDefaults.standard.bool(forKey: "addedLoginItem") {
            setLaunchAtLogin(true)
            UserDefaults.standard.set(SMAppService.mainApp.status != .notRegistered, forKey: "addedLoginItem")
        }

        settings.set = { [weak self] setting, on in self?.change(setting, to: on) }
        settings.record = { [weak self] role in self?.record(role) }
        settings.refresh = { [weak self] in self?.syncSettings() }
        settings.layout = { [weak self] guiding in
            guard let window = self?.settingsWindow else { return }
            window.level = guiding ? .floating : .normal
            window.setContentSize(NSSize(width: guiding ? 320 : 760, height: 540))
            if guiding, let screen = window.screen?.visibleFrame {
                // At the right edge, out of System Settings' way.
                window.setFrameOrigin(NSPoint(x: screen.maxX - window.frame.width - 16, y: screen.midY - window.frame.height / 2))
            } else {
                window.center()
            }
        }
        settings.allow = { [weak self] again in
            // macOS shows its prompt once; after that only the settings pane helps.
            Access.prompt()
            if again { self?.openAccessibilitySettings() }
        }
        // Starting with the Mac stays quiet in the menu bar, unless access is still missing.
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem || !Access.all {
            openSettings()
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                // Drops an entry left by a copy signed differently, which macOS would otherwise keep rejecting.
                try? SMAppService.mainApp.unregister()
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("TwinSnap: cannot change the login item: %@", error.localizedDescription)
        }
    }

    private func unregisterShortcuts() {
        shortcutKeys.forEach(unregisterHotKey)
        shortcutKeys = []
    }

    private func registerShortcuts() {
        unregisterShortcuts()
        let pair = settings.pairShortcut, switcher = settings.switcherShortcut
        let pairKey = registerHotKey(pair.key, pair.modifiers) { [weak self] in self?.togglePair() }
        // Shift with the switcher shortcut goes backwards.
        let switching = [(0, 1), (shiftKey, -1)].compactMap { extra, delta in
            registerHotKey(switcher.key, switcher.modifiers | extra) { [weak self] in
                self?.switchWindows(delta, holding: switcher.modifiers)
            }
        }
        hotKeyWorks = pairKey != nil
        switcherWorks = switching.count == 2
        shortcutKeys = [pairKey].compactMap { $0 } + switching
    }

    /// Waits for the next key press and makes it the shortcut for `role`. Nil, Esc or a second click stops.
    private func record(_ role: Shortcut.Role?) {
        if role == nil && settings.recording == nil { return }
        let stop = role == nil || role == settings.recording
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        settings.recording = stop ? nil : role
        settings.shortcutError = nil
        guard !stop, let role else { return registerShortcuts() }
        unregisterShortcuts()  // or pressing a current shortcut would run it instead
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.recorded(event, for: role)
            return nil
        }
    }

    private func recorded(_ event: NSEvent, for role: Shortcut.Role) {
        let shortcut = Shortcut(event)
        if shortcut.key == kVK_Escape && shortcut.modifiers == 0 { return record(nil) }
        let other = role == .pair ? settings.switcherShortcut : settings.pairShortcut
        // Still recording after a refusal, so another combination can be tried straight away.
        if let problem = shortcut.problem(as: role, other: other) { return settings.shortcutError = problem }
        let old = role == .pair ? settings.pairShortcut : settings.switcherShortcut
        settings.use(shortcut, for: role)
        record(nil)
        if role == .pair ? !hotKeyWorks : !switcherWorks {
            settings.use(old, for: role)
            registerShortcuts()
            settings.shortcutError = "macOS refused \(shortcut.text). Try another."
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if settings.recording != nil { record(nil) }
    }

    /// Opening TwinSnap.app while it is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return true
    }

    @objc private func openSettings() {
        syncSettings()
        // `-showWelcome YES` as a launch argument replays it.
        if !Access.all || UserDefaults.standard.bool(forKey: "showWelcome") { settings.welcome = true }
        if settingsWindow == nil {
            let content = NSHostingController(rootView: RootView(model: settings))
            content.safeAreaRegions = []  // the design runs under the title bar
            let window = NSWindow(contentViewController: content)
            window.title = "TwinSnap"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.setActivationPolicy(.regular)  // in the Dock and Command+Tab while the window is open
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Back to the menu bar only.
    func windowWillClose(_ notification: Notification) {
        if settings.recording != nil { record(nil) }
        settings.guiding = false
        NSApp.setActivationPolicy(.accessory)
    }

    /// Only publishes real changes, so the window does not redraw every second.
    private func syncSettings() {
        func update(_ key: ReferenceWritableKeyPath<SettingsModel, Bool>, _ value: Bool) {
            if settings[keyPath: key] != value { settings[keyPath: key] = value }
        }
        update(\.autoPair, autoPair)
        update(\.commandTab, useCommandTab)
        update(\.previews, showPreviews)
        update(\.launchAtLogin, SMAppService.mainApp.status == .enabled)
        let wasTrusted = settings.accessibility
        update(\.accessibility, Access.all)
        if !wasTrusted && settings.accessibility && settings.welcome {
            watcher.watchRunningApps()
            applyCommandTab()
            settings.guiding = false
            // Back in front of System Settings, so the pairing is seen.
            settingsWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        update(\.screenRecording, CGPreflightScreenCaptureAccess())
    }

    private func change(_ setting: Setting, to on: Bool) {
        switch setting {
        case .launchAtLogin:
            setLaunchAtLogin(on)
            // If macOS did not take it, show the list where the user can, instead of the switch silently flipping back.
            if on && SMAppService.mainApp.status != .enabled { SMAppService.openSystemSettingsLoginItems() }
        case .autoPair:
            autoPair = on
            watcher.watchRunningApps()
        case .commandTab:
            useCommandTab = on
            applyCommandTab()
        case .previews:
            showPreviews = on
            if on && !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
        }
        syncSettings()
    }

    func applicationWillTerminate(_ notification: Notification) {
        restoreCommandTab()
    }

    /// Takes Command+Tab over from macOS when the setting is on, otherwise gives it back.
    private func applyCommandTab() {
        commandTabKeys.forEach(unregisterHotKey)
        commandTabKeys = []
        // Without Accessibility our switcher cannot work, so macOS keeps its own.
        if useCommandTab && AXIsProcessTrusted() {
            // Recorded first, so a crash in between is still cleaned up on the next launch.
            UserDefaults.standard.set(true, forKey: "tookCommandTab")
            if setNativeCommandTab(enabled: false) {
                commandTabKeys = [(cmdKey, 1), (cmdKey | shiftKey, -1)].compactMap { modifiers, delta in
                    registerHotKey(kVK_Tab, modifiers) { [weak self] in
                        self?.switchWindows(delta, holding: cmdKey)
                    }
                }
                if commandTabKeys.count == 2 { return }
            }
        }
        restoreCommandTab()
    }

    /// Only undoes our own change, leaving another switcher app's alone.
    private func restoreCommandTab() {
        commandTabKeys.forEach(unregisterHotKey)
        commandTabKeys = []
        if UserDefaults.standard.bool(forKey: "tookCommandTab") && setNativeCommandTab(enabled: true) {
            UserDefaults.standard.set(false, forKey: "tookCommandTab")
        }
    }

    private func focusChanged(after delay: TimeInterval = 0) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Pending moves go first: raising the old partner would bury the window just dragged beside.
            if !moved.isEmpty { return self.focusChanged(after: 1.0 / 60) }
            guard let window = focusedWindow(includingOwn: true) else { return }
            // Raise while the button is still down, except where the press may start a window drag.
            if NSEvent.pressedMouseButtons != 0 && mouseIsOnTitleBar(of: window) {
                return self.focusChanged(after: 1.0 / 60)
            }
            noteFocus(window)
            guard let partner = pairing.partner(of: window) else { return }
            if partner.isDead { return pairing.unpair(window) }
            raiser.raise(partner, behind: window)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // shortcut: the top 40 points stand in for the title bar; a window dragged by its body raises early.
    private func mouseIsOnTitleBar(of window: AXUIElement) -> Bool {
        guard let frame = window.frame, let primary = NSScreen.screens.first else { return true }
        let mouse = NSEvent.mouseLocation  // bottom-left origin, unlike window frames
        let point = CGPoint(x: mouse.x, y: primary.frame.maxY - mouse.y)
        return frame.contains(point) && point.y - frame.minY < 40
    }

    private func noteFocus(_ window: AXUIElement) {
        recent.removeAll { $0 == window }
        recent.insert(window, at: 0)
    }

    private func switchWindows(_ delta: Int, holding modifiers: Int) {
        if switcher.isOpen { return switcher.step(delta) }
        guard AXIsProcessTrusted() else { return NSSound.beep() }
        prune()
        let focused = focusedWindow(includingOwn: true)
        if let focused { noteFocus(focused) }
        recent = byRecency(allWindows(), recent: recent)
        let groups = tiles(recent, pairing: pairing)
        guard !groups.isEmpty, let screen = screen(of: focused) else { return NSSound.beep() }

        // Forward starts on the previous window, unless the current one is not in the list.
        let start = focused.map { groups[0].contains($0) } == true ? 1 : 0
        let selected = delta > 0 ? min(start, groups.count - 1) : groups.count - 1
        let items = groups.map { group in
            group.map { window in
                let app = NSRunningApplication(processIdentifier: window.pid)
                let name = app?.localizedName ?? "?", title = window.title, id = windowID(of: window)
                return Switcher.Item(id: id, icon: app?.icon, app: name, title: title.isEmpty ? name : title,
                                     preview: showPreviews ? id.flatMap(thumbnails.cached) : nil)
            }
        }
        switcher.open(items, selected: selected, on: screen, theme: settings.theme,
                      fullScreen: settings.fullScreenSwitcher, holding: modifiers) { [weak self] choice in
            self?.switchTo(groups[choice])
        }
        guard showPreviews else { return }
        thumbnails.refresh(Set(items.joined().compactMap(\.id))) { [weak self] id, image in
            self?.switcher.setPreview(image, for: id)
        }
    }

    private func switchTo(_ group: [AXUIElement]) {
        guard let window = group.first, !window.isDead else { return NSSound.beep() }
        raiser.bring(group)
        noteFocus(window)
        if group.count > 1 {
            // A partner that was hidden takes a moment to reappear.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.focusChanged() }
        }
    }

    /// The screen showing `window`, or the main one.
    private func screen(of window: AXUIElement?) -> NSScreen? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let id = window?.frame.map { display(of: $0) }
        return NSScreen.screens.first { $0.deviceDescription[key] as? CGDirectDisplayID == id } ?? NSScreen.main
    }

    /// Checks pairs and splits once windows have stopped moving and the mouse button is up.
    private func movesSettled() {
        pendingMoves?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons != 0 { return self.movesSettled() }
            let windows = moved
            moved = []
            windows.forEach(windowSettled)
        }
        pendingMoves = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// A pair survives a move or resize only while the two still form a split (divider drag)
    /// and the window has not been put beside a different one.
    private func windowSettled(_ window: AXUIElement) {
        prune()
        // Visible, uncovered and unpaired: only the shortcut may take a window out of another pair.
        // The current partner is paired too, so it is never returned here.
        let other = autoPair
            ? splitPartner(of: window, allowed: { self.pairing.partner(of: $0) == nil })
            : nil
        if let partner = pairing.partner(of: window) {
            if other == nil && areSplit(window, partner) { return }
            pairing.unpair(window)
            flash("Unpaired")
        }
        if let other {
            pairing.pair(window, other)
            flash("Paired")
        }
    }

    private func prune() {
        for (a, b) in pairing.pairs where a.isDead || b.isDead { pairing.unpair(a) }
    }

    private func togglePair() {
        guard AXIsProcessTrusted(), let window = focusedWindow() else { return NSSound.beep() }
        if pairing.partner(of: window) != nil {
            pairing.unpair(window)
            flash("Unpaired")
        } else if window.isStandardWindow, let other = frontmostNeighbour(of: window) {
            pairing.pair(window, other)
            moved.subtract([window, other])  // a move from before pairing must not undo it
            watcher.watchRunningApps()  // covers apps that predate the Accessibility grant
            raiser.raise(other, behind: window)
            flash("Paired")
        } else {
            NSSound.beep()
            flash("Nothing to pair")
        }
    }

    private func flash(_ text: String) {
        statusItem.button?.title = " " + text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.statusItem.button?.title = "" }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        prune()

        if !Access.all {
            add(menu, "Allow \(Access.name)…", #selector(openSettings))
        }
        add(menu, "Settings…", #selector(openSettings))
        if showPreviews && !CGPreflightScreenCaptureAccess() {
            add(menu, "Allow Screen Recording for previews…", #selector(openScreenRecordingSettings))
        }
        if !hotKeyWorks { add(menu, "\(settings.pairShortcut.text) is unavailable") }
        if !switcherWorks { add(menu, "\(settings.switcherShortcut.text) is unavailable") }
        for (a, b) in pairing.pairs { add(menu, "\(name(a))  +  \(name(b))") }
        if pairing.pairs.isEmpty {
            add(menu, "No pairs (\(settings.pairShortcut.text))")
        } else {
            add(menu, "Unpair All", #selector(unpairAll))
        }
        menu.addItem(.separator())
        add(menu, "Auto-pair split windows", #selector(toggleAutoPair))
        menu.items.last?.state = autoPair ? .on : .off
        // Retried here in case Accessibility was granted after launch.
        if useCommandTab && commandTabKeys.isEmpty { applyCommandTab() }
        add(menu, "Use Command+Tab for switching", #selector(toggleCommandTab))
        menu.items.last?.state = useCommandTab ? .on : .off
        if useCommandTab && commandTabKeys.isEmpty { add(menu, "Command+Tab is unavailable") }
        menu.addItem(NSMenuItem(title: "Quit TwinSnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector? = nil) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    private func name(_ window: AXUIElement) -> String {
        let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "?"
        let title = window.title
        return title.isEmpty ? app : "\(app): \(title.prefix(30))"
    }

    @objc private func toggleAutoPair() { change(.autoPair, to: !autoPair) }

    @objc private func toggleCommandTab() { change(.commandTab, to: !useCommandTab) }

    @objc private func unpairAll() { pairing = Pairing() }

    @objc private func openScreenRecordingSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
