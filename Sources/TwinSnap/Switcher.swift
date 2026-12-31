import AppKit
import Carbon.HIToolbox

/// The switcher panel. It never takes focus; releasing the held keys, or clicking, picks a card.
final class Switcher {
    struct Item {
        let id: CGWindowID?
        let icon: NSImage?
        let app: String
        let title: String
        let preview: CGImage?
    }

    private var panel: NSPanel?
    private var view: SwitcherView?
    private var selected = 0
    private var timer: Timer?
    private var keys: [EventHotKeyRef] = []
    private var commit: (Int) -> Void = { _ in }

    var isOpen: Bool { panel != nil }

    /// Each tile holds one window, or two for a pair.
    func open(_ tiles: [[Item]], selected: Int, on screen: NSScreen, theme: Theme, fullScreen: Bool,
              holding modifiers: Int, commit: @escaping (Int) -> Void) {
        close()
        self.selected = selected
        self.commit = commit

        let area = screen.visibleFrame
        let view = SwitcherView(tiles, maxSize: NSSize(width: area.width * 0.92, height: area.height * 0.9),
                                theme: theme, fullScreen: fullScreen)
        view.select(selected, animated: false)
        view.onHover = { [weak self] index in
            guard let self, index != self.selected else { return }
            self.selected = index
            self.view?.select(index, animated: true)
        }
        view.onClick = { [weak self] index in
            guard let self else { return }
            let commit = self.commit
            close()
            commit(index)
        }
        self.view = view
        let origin = NSPoint(x: (area.midX - view.frame.width / 2).rounded(),
                             y: (area.midY - view.frame.height / 2).rounded())
        // Full screen covers the whole display, so the desktop behind the tiles can blur and dim.
        let frame = fullScreen ? screen.frame : NSRect(origin: origin, size: view.frame.size)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.acceptsMouseMovedEvents = true
        panel.hasShadow = !fullScreen
        let backdrop = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        backdrop.material = .hudWindow
        backdrop.appearance = NSAppearance(named: .darkAqua)
        backdrop.state = .active
        let tint = NSView(frame: backdrop.bounds)
        tint.wantsLayer = true
        if fullScreen {
            tint.layer?.backgroundColor = NSColor(white: 0, alpha: 0.4).cgColor
        } else {
            // Smoked glass. The mask rounds the blur and the shadow; a layer's corner radius would not.
            backdrop.maskImage = Self.roundedMask
            tint.layer?.backgroundColor = Theme.switcher.withAlphaComponent(0.8).cgColor
            tint.layer?.cornerRadius = Self.cornerRadius
            tint.layer?.borderWidth = 1
            tint.layer?.borderColor = NSColor(white: 1, alpha: 0.2).cgColor
        }
        view.setFrameOrigin(NSPoint(x: origin.x - frame.minX, y: origin.y - frame.minY))
        backdrop.addSubview(tint)
        backdrop.addSubview(view)
        panel.contentView = backdrop
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }
        panel.orderFrontRegardless()
        self.panel = panel

        // Registered only while open, so these keys keep their usual job the rest of the time.
        keys = [
            registerHotKey(kVK_Escape, modifiers) { [weak self] in self?.close() },
            registerHotKey(kVK_ANSI_Grave, modifiers) { [weak self] in self?.step(-1) },
        ].compactMap { $0 }

        let flags = Shortcut(key: 0, modifiers: modifiers, keyName: "").flags
        // Polled, so a release that happened before the panel appeared is not missed.
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self, !NSEvent.modifierFlags.isSuperset(of: flags) else { return }
            let choice = self.selected, commit = self.commit
            close()
            commit(choice)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static let cornerRadius: CGFloat = 24

    /// A rounded square that stretches in the middle.
    private static let roundedMask: NSImage = {
        let side = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }()

    func step(_ delta: Int) {
        guard let view, view.count > 0 else { return }
        selected = (selected + delta + view.count) % view.count
        view.select(selected, animated: true)
    }

    func setPreview(_ image: CGImage, for id: CGWindowID) {
        view?.setPreview(image, for: id)
    }

    func close() {
        timer?.invalidate()
        timer = nil
        keys.forEach(unregisterHotKey)
        keys = []
        panel?.orderOut(nil)
        panel = nil
        view = nil
    }
}

/// One preview per window; a pair is two joined previews. Full screen, the selected tile steps forward with a ring.
/// On the smoked glass panel, a card in the accent colour glides behind it and its title sits in a pill.
final class SwitcherView: NSView {
    private struct Slot {
        let well: NSView
        let icon: NSImageView
        let badge: NSImageView
    }

    private struct Tile {
        let view: NSView
        let ring: NSView
        let label: NSTextField
        let pill: NSView
    }

    /// Spacing of one style. Tiles are laid out at the size of a selected one (`zoom`) and shrunk to `resting`
    /// when not selected, so the selected one is sharp.
    private struct Metrics { let zoom, resting, padding, gap: CGFloat }

    private static let rowGap: CGFloat = 24, inset: CGFloat = 5
    private static let seam: CGFloat = 2, labelGap: CGFloat = 8, labelHeight: CGFloat = 18

    private let theme: Theme
    private let fullScreen: Bool
    private let metrics: Metrics
    private let highlight = NSView()
    private var tiles: [Tile] = []
    private var slots: [CGWindowID: Slot] = [:]

    var count: Int { tiles.count }
    var onHover: (Int) -> Void = { _ in }
    var onClick: (Int) -> Void = { _ in }

    init(_ groups: [[Switcher.Item]], maxSize: NSSize, theme: Theme, fullScreen: Bool) {
        self.theme = theme
        self.fullScreen = fullScreen
        let metrics = fullScreen ? Metrics(zoom: 1.1, resting: 0.94 / 1.1, padding: 30, gap: 22)
            : Metrics(zoom: 1, resting: 1, padding: 22, gap: 10)
        self.metrics = metrics
        let zoom = metrics.zoom, padding = metrics.padding, gap = metrics.gap
        // Shrink the previews until every row fits on the screen.
        var preview = NSSize.zero, rows: [[[Switcher.Item]]] = [], size = NSSize.zero
        for scale in [1, 0.85, 0.7, 0.55, 0.42] as [CGFloat] {
            preview = NSSize(width: (208 * zoom * scale).rounded(), height: (146 * zoom * scale).rounded())
            rows = [[]]
            var rowWidth = padding * 2 - gap
            for group in groups {
                let width = Self.tileSize(group.count, preview).width / zoom + gap
                if rowWidth + width > maxSize.width && !rows[rows.count - 1].isEmpty {
                    rows.append([])
                    rowWidth = padding * 2 - gap
                }
                rows[rows.count - 1].append(group)
                rowWidth += width
            }
            let widest = rows.map { Self.rowWidth($0, preview, metrics) }.max() ?? 0
            size = NSSize(width: widest + padding * 2,
                          height: CGFloat(rows.count) * (Self.tileSize(1, preview).height / zoom + Self.rowGap)
                              - Self.rowGap + padding * 2)
            if size.height <= maxSize.height { break }
        }
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        highlight.wantsLayer = true
        highlight.layer?.backgroundColor = theme.nsColor(\.accent).cgColor
        highlight.layer?.cornerRadius = 13
        highlight.isHidden = fullScreen
        addSubview(highlight)

        let height = Self.tileSize(1, preview).height / zoom
        var midY = size.height - padding - height / 2
        for row in rows {
            var x = (size.width - Self.rowWidth(row, preview, metrics)) / 2
            for group in row {
                let full = Self.tileSize(group.count, preview), width = full.width / zoom
                addTile(group, at: NSRect(x: (x + width / 2 - full.width / 2).rounded(),
                                          y: (midY - full.height / 2).rounded(),
                                          width: full.width, height: full.height), preview: preview)
                x += width + gap
            }
            midY -= height + Self.rowGap
        }
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - Mouse

    // The panel never takes focus, so it has to ask for moves and accept the first click.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways], owner: self))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Icons and labels must not swallow the events.
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    // Only real movement selects, so a pointer resting where the panel opens changes nothing.
    override func mouseMoved(with event: NSEvent) {
        if let index = tile(at: event) { onHover(index) }
    }

    override func mouseUp(with event: NSEvent) {
        if let index = tile(at: event) { onClick(index) }
    }

    /// The nearest of the tiles under the pointer: full screen, their frames overlap a little.
    private func tile(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return tiles.indices.filter { tiles[$0].view.frame.contains(point) }
            .min { abs(tiles[$0].view.frame.midX - point.x) < abs(tiles[$1].view.frame.midX - point.x) }
    }

    private static func tileSize(_ windows: Int, _ preview: NSSize) -> NSSize {
        NSSize(width: CGFloat(windows) * preview.width + CGFloat(windows - 1) * seam + inset * 2,
               height: preview.height + inset * 2 + labelGap + labelHeight)
    }

    private static func rowWidth(_ row: [[Switcher.Item]], _ preview: NSSize, _ metrics: Metrics) -> CGFloat {
        row.reduce(-metrics.gap) { $0 + tileSize($1.count, preview).width / metrics.zoom + metrics.gap }
    }

    private func addTile(_ group: [Switcher.Item], at frame: NSRect, preview: NSSize) {
        let tile = NSView(frame: frame)
        tile.wantsLayer = true
        addSubview(tile)

        let cardHeight = preview.height + Self.inset * 2
        let ring = NSView(frame: NSRect(x: 0, y: frame.height - cardHeight, width: frame.width, height: cardHeight))
        ring.wantsLayer = true
        ring.layer?.backgroundColor = theme.nsColor(\.accent).cgColor
        ring.layer?.cornerRadius = 13
        ring.alphaValue = 0
        tile.addSubview(ring)

        for (i, item) in group.enumerated() {
            let x = Self.inset + CGFloat(i) * (preview.width + Self.seam)
            let well = NSView(frame: NSRect(origin: NSPoint(x: x, y: ring.frame.minY + Self.inset), size: preview))
            well.wantsLayer = true
            well.layer?.backgroundColor = Theme.switcher.cgColor
            well.layer?.cornerRadius = 9
            well.layer?.borderWidth = 1
            well.layer?.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
            well.layer?.masksToBounds = true
            well.layer?.contentsGravity = .resizeAspect
            tile.addSubview(well)

            let side = (preview.height * 0.45).rounded()
            let icon = NSImageView(frame: NSRect(x: well.frame.midX - side / 2, y: well.frame.midY - side / 2,
                                                 width: side, height: side))
            let small = (preview.height * 0.24).rounded()
            let badge = NSImageView(frame: NSRect(x: x + 5, y: well.frame.minY + 5, width: small, height: small))
            for image in [icon, badge] {
                image.image = item.icon
                image.imageScaling = .scaleProportionallyUpOrDown
                tile.addSubview(image)
            }
            badge.isHidden = true

            let slot = Slot(well: well, icon: icon, badge: badge)
            if let id = item.id { slots[id] = slot }
            if let image = item.preview { show(image, in: slot) }
        }

        let label = NSTextField(labelWithString: group.map(\.title).joined(separator: " + "))
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityLabel(group.map { $0.title == $0.app ? $0.app : "\($0.app), \($0.title)" }
            .joined(separator: " paired with "))
        let margin: CGFloat = fullScreen ? 0 : 10  // room for the ends of the pill
        label.frame = NSRect(x: margin, y: 0, width: frame.width - margin * 2, height: Self.labelHeight)
        let pillWidth = min(label.intrinsicContentSize.width.rounded(.up) + margin * 2, frame.width)
        let pill = NSView(frame: NSRect(x: (frame.width - pillWidth) / 2, y: -2, width: pillWidth, height: Self.labelHeight + 4))
        pill.wantsLayer = true
        pill.layer?.backgroundColor = theme.nsColor(\.accent).cgColor
        pill.layer?.cornerRadius = pill.frame.height / 2
        pill.alphaValue = 0
        tile.addSubview(pill)
        tile.addSubview(label)
        tiles.append(Tile(view: tile, ring: ring, label: label, pill: pill))
    }

    private func show(_ image: CGImage, in slot: Slot) {
        slot.well.layer?.contents = image
        slot.icon.isHidden = true
        slot.badge.isHidden = false
    }

    func setPreview(_ image: CGImage, for id: CGWindowID) {
        if let slot = slots[id] { show(image, in: slot) }
    }

    func select(_ index: Int, animated: Bool) {
        guard tiles.indices.contains(index) else { return }
        NSAnimationContext.runAnimationGroup { context in
            let moves = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            context.duration = moves ? 0.16 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = moves
            for (i, tile) in tiles.enumerated() {
                let selected = i == index
                guard fullScreen else {
                    tile.label.textColor = selected ? .black : NSColor(white: 1, alpha: 0.82)
                    tile.pill.alphaValue = selected ? 1 : 0
                    if selected { highlight.frame = tile.ring.frame.offsetBy(dx: tile.view.frame.minX, dy: tile.view.frame.minY) }
                    continue
                }
                tile.view.layer?.zPosition = selected ? 1 : 0
                // Not `transform`: AppKit resets that when the view first appears.
                tile.view.layer?.sublayerTransform = selected ? CATransform3DIdentity : shrink(tile.view)
                tile.ring.alphaValue = selected ? 1 : 0
            }
        }
    }

    /// Shrinks around the middle of the tile, wherever AppKit put the layer's anchor.
    private func shrink(_ view: NSView) -> CATransform3D {
        let resting = metrics.resting, anchor = view.layer?.anchorPoint ?? .zero
        let x = (0.5 - anchor.x) * view.bounds.width * (1 - resting)
        let y = (0.5 - anchor.y) * view.bounds.height * (1 - resting)
        return CATransform3DConcat(CATransform3DMakeScale(resting, resting, 1), CATransform3DMakeTranslation(x, y, 0))
    }
}
