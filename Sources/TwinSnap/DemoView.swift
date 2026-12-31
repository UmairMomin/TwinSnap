import SwiftUI

enum Demo { case pair, snap, divider, unpair, forward, back, cancel }

/// A tiny desktop that acts out one feature the way it happens for real: a cursor drags windows,
/// keys go down (reported through `pressed`), the switcher opens over the windows it switches.
struct DemoView: View {
    let demo: Demo
    let keys: [String]
    let theme: Theme
    let fullScreen: Bool
    @Binding var pressed: Set<String>
    /// Called when the demo has played once. Without it the demo repeats.
    var onFinish: (() -> Void)?
    @State private var desk = Desktop()
    @Namespace private var tiles
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 352, height: 236)
    private static let left = CGRect(x: 6, y: 20, width: 168, height: 210)
    private static let right = CGRect(x: 178, y: 20, width: 168, height: 210)

    private enum Window: String, CaseIterable {
        case inbox = "Inbox", docs = "Docs", notes = "Notes", terminal = "Terminal"

        var color: Color {
            switch self {
            case .inbox: Color(red: 0.18, green: 0.68, blue: 0.58)
            case .docs: Color(red: 0.54, green: 0.39, blue: 0.85)
            case .notes: Color(red: 0.88, green: 0.54, blue: 0.24)
            case .terminal: Color(red: 0.24, green: 0.53, blue: 0.84)
            }
        }
    }

    private struct Desktop {
        var frames: [Window: CGRect] = [
            .inbox: DemoView.left, .docs: DemoView.right,
            .notes: CGRect(x: 88, y: 56, width: 178, height: 136), .terminal: CGRect(x: 44, y: 84, width: 188, height: 128),
        ]
        /// Front-most first. A pair is one group, as in the real switcher.
        var order: [[Window]] = []
        var cursor: CGPoint?
        var resizing = false
        var zone: CGRect?
        var linked = false
        var status = ""
        var selected: Int?
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            theme.color(\.desktop)
            windows.blur(radius: fullScreen && desk.selected != nil ? 3 : 0)
            menuBar.zIndex(10)
            if let selected = desk.selected { switcher(selected).zIndex(11) }
            if let point = desk.cursor { cursor(at: point).zIndex(12) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: keys) {
            guard !reduceMotion else { return showStill() }
            // Sleeping throws once the view goes away, which ends the loop.
            while (try? await play()) != nil {
                if let onFinish { return onFinish() }
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Scripts

    private func play() async throws {
        pressed = []
        desk.selected = nil
        switch demo {
        case .pair: try await playPair()
        case .snap: try await playSnap()
        case .divider: try await playDivider()
        case .unpair: try await playUnpair()
        case .forward, .back, .cancel: try await playSwitch()
        }
    }

    /// Reduce Motion: one frame that shows the result.
    private func showStill() {
        pressed = []
        switch demo {
        case .forward, .back, .cancel:
            desk.order = [[.notes], [.inbox, .docs], [.terminal]]
            desk.selected = 1
        case .unpair:
            desk.order = [[.docs], [.inbox]]
            desk.frames[.docs] = CGRect(x: 132, y: 76, width: 156, height: 128)
        default:
            desk.order = [[.inbox, .docs]]
            desk.linked = true
        }
    }

    private func playPair() async throws {
        reset([[.inbox], [.docs]], cursor: CGPoint(x: 90, y: 150))
        try await wait(0.9)
        try await shortcut()
        setLinked(true)
        try await wait(1.1)
        // Another window covers the pair; one click on either half brings both back.
        withAnimation(.easeOut(duration: 0.2)) {
            desk.linked = false
            desk.order = [[.notes], [.inbox, .docs]]
        }
        try await wait(0.8)
        try await moveCursor(to: CGPoint(x: 312, y: 150))
        try await click()
        desk.order = [[.inbox, .docs], [.notes]]
        withAnimation(.spring(duration: 0.3)) { desk.linked = true }
        try await wait(1.8)
    }

    private func playSnap() async throws {
        reset([[.docs], [.inbox]], cursor: CGPoint(x: 236, y: 190))
        desk.frames[.inbox] = CGRect(x: 28, y: 42, width: 148, height: 118)
        desk.frames[.docs] = CGRect(x: 146, y: 88, width: 152, height: 124)
        try await wait(0.7)
        try await snap(.inbox, to: Self.left, edge: 2)
        try await wait(0.3)
        try await snap(.docs, to: Self.right, edge: Self.size.width - 3)
        try await wait(0.3)
        setLinked(true)
        try await wait(2)
    }

    private func playDivider() async throws {
        reset([[.inbox, .docs]], cursor: CGPoint(x: 240, y: 180), linked: true)
        try await wait(0.6)
        try await moveCursor(to: CGPoint(x: 176, y: 160))
        desk.resizing = true
        try await wait(0.3)
        for split in [248, 116, 176] as [CGFloat] {
            withAnimation(.easeInOut(duration: 0.9)) {
                desk.cursor?.x = split
                desk.frames[.inbox]?.size.width = split - 2 - Self.left.minX
                desk.frames[.docs] = CGRect(x: split + 2, y: Self.right.minY,
                                            width: Self.right.maxX - split - 2, height: Self.right.height)
            }
            try await wait(1.3)
        }
        desk.resizing = false
        try await wait(0.4)
    }

    private func playUnpair() async throws {
        reset([[.inbox, .docs]], cursor: CGPoint(x: 120, y: 170), linked: true)
        try await wait(0.9)
        try await shortcut()
        setLinked(false)
        try await wait(1.1)
        try await shortcut()
        setLinked(true)
        try await wait(0.9)
        // Pulling a snapped window away gives it its old size back.
        try await grab(.docs)
        withAnimation(.easeOut(duration: 0.15)) { desk.linked = false }
        try await drag(.docs, to: CGRect(x: 132, y: 76, width: 156, height: 128))
        try await wait(0.3)
        setLinked(false)
        try await wait(1.6)
    }

    /// Runs on from the last round, so the tiles reorder by recent use like the real ones.
    private func playSwitch() async throws {
        if desk.order.isEmpty { reset([[.notes], [.inbox, .docs], [.terminal]], cursor: nil) }
        try await wait(1)
        press(keys[0])
        try await wait(0.35)
        press(keys[1])
        withAnimation(.easeOut(duration: 0.12)) { desk.selected = 1 }
        try await wait(0.15)
        lift(keys[1])
        try await wait(0.75)
        if demo == .cancel {
            press("esc")
            desk.selected = nil
            try await wait(0.15)
            lift("esc")
            try await wait(0.4)
            lift(keys[0])
            return try await wait(0.9)
        }
        try await tap(keys[1]) { select(2) }
        try await wait(0.75)
        if demo == .back {
            try await tap("`") { select(1) }
            try await wait(0.75)
        }
        // Letting go of the held key is what switches.
        lift(keys[0])
        let choice = desk.selected ?? 0
        desk.selected = nil
        desk.order.insert(desk.order.remove(at: choice), at: 0)
        try await wait(0.9)
    }

    // MARK: - Moves

    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    private func reset(_ order: [[Window]], cursor: CGPoint?, linked: Bool = false) {
        withAnimation(.easeInOut(duration: 0.35)) { desk = Desktop(order: order, cursor: cursor, linked: linked) }
    }

    private func press(_ key: String) { withAnimation(.easeOut(duration: 0.08)) { _ = pressed.insert(key) } }

    private func lift(_ key: String) { withAnimation(.easeOut(duration: 0.15)) { _ = pressed.remove(key) } }

    private func tap(_ key: String, _ action: () -> Void) async throws {
        press(key)
        action()
        try await wait(0.15)
        lift(key)
    }

    private func shortcut() async throws {
        for key in keys {
            press(key)
            try await wait(0.12)
        }
        try await wait(0.15)
        keys.forEach(lift)
    }

    private func select(_ index: Int) { withAnimation(.easeOut(duration: 0.13)) { desk.selected = index } }

    private func setLinked(_ on: Bool) {
        withAnimation(.spring(duration: 0.35, bounce: 0.4)) {
            desk.linked = on
            desk.status = on ? "Paired" : "Unpaired"
        }
    }

    private func moveCursor(to point: CGPoint) async throws {
        withAnimation(.easeInOut(duration: 0.55)) { desk.cursor = point }
        try await wait(0.6)
    }

    private func click() async throws { try await wait(0.12) }

    /// Moves the cursor to the title bar and brings the window forward.
    private func grab(_ window: Window) async throws {
        guard let frame = desk.frames[window] else { return }
        try await moveCursor(to: CGPoint(x: frame.minX + 64, y: frame.minY + 8))
        let others = desk.order.joined().filter { $0 != window }
        desk.order = [[window]] + others.map { [$0] }
        try await click()
    }

    /// Window and cursor share one curve, so the cursor stays on the title bar.
    private func drag(_ window: Window, to frame: CGRect) async throws {
        withAnimation(.easeInOut(duration: 0.75)) {
            desk.frames[window] = frame
            desk.cursor = CGPoint(x: frame.minX + 64, y: frame.minY + 8)
        }
        try await wait(0.75)
    }

    /// Drags a window to a screen edge, shows where it will land, then drops it there.
    private func snap(_ window: Window, to target: CGRect, edge: CGFloat) async throws {
        try await grab(window)
        guard let size = desk.frames[window]?.size else { return }
        try await drag(window, to: CGRect(origin: CGPoint(x: edge - 64, y: 88), size: size))
        withAnimation(.easeOut(duration: 0.2)) { desk.zone = target }
        try await wait(0.55)
        withAnimation(.spring(duration: 0.35, bounce: 0.15)) {
            desk.zone = nil
            desk.frames[window] = target
        }
        try await wait(0.4)
    }

    // MARK: - Drawing

    private var windows: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Window.allCases, id: \.self) { window in
                if let depth = desk.order.firstIndex(where: { $0.contains(window) }), let frame = desk.frames[window] {
                    self.window(window, frame.size)
                        .compositingGroup()  // one shadow for the window, not one per line
                        .shadow(color: .black.opacity(0.35), radius: depth == 0 ? 5 : 2, y: 2)
                        .offset(x: frame.minX, y: frame.minY)
                        .zIndex(Double(-depth))
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            if let zone = desk.zone {
                RoundedRectangle(cornerRadius: 6)
                    .fill(theme.color(\.accent).opacity(0.2))
                    .strokeBorder(theme.color(\.accent), lineWidth: 2)
                    .frame(width: zone.width, height: zone.height)
                    .offset(x: zone.minX, y: zone.minY)
                    .zIndex(-0.5)  // behind the window being dragged
                    .transition(.opacity)
            }
            if desk.linked, let frame = desk.frames[.inbox] {
                knot.position(x: frame.maxX + 2, y: frame.midY)
                    .zIndex(1)
                    .transition(.scale.combined(with: .opacity))
            }
        }
    }

    private func window(_ window: Window, _ size: CGSize, scale: CGFloat = 1) -> some View {
        VStack(alignment: .leading, spacing: 6 * scale) {
            HStack(spacing: 3 * scale) {
                ForEach([Color.red, .yellow, .green], id: \.self) {
                    Circle().fill($0).frame(width: 5 * scale, height: 5 * scale)
                }
            }
            ForEach([0.8, 0.55, 0.7], id: \.self) { share in
                Capsule().fill(window.color.opacity(0.8))
                    .frame(width: max(0, size.width - 14 * scale) * share, height: 4 * scale)
            }
        }
        .padding(7 * scale)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: 6 * scale))
    }

    private var knot: some View {
        Image(systemName: "link")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 22, height: 22)
            .background(theme.color(\.accent), in: Circle())
    }

    /// TwinSnap's own menu bar item, which says "Paired" and "Unpaired" for real too.
    private var menuBar: some View {
        HStack(spacing: 3) {
            Spacer()
            Text(desk.status)
            Image(nsImage: Logo.menuBar).resizable().frame(width: 11, height: 11)
        }
        .font(.system(size: 8, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .frame(width: Self.size.width, height: 14)
        .background(.black.opacity(0.4))
    }

    private func cursor(at point: CGPoint) -> some View {
        let cursor = desk.resizing ? NSCursor.resizeLeftRight : .arrow
        return Image(nsImage: cursor.image)
            .contentTransition(.identity)  // otherwise it fades from place to place instead of moving
            .offset(x: point.x - cursor.hotSpot.x, y: point.y - cursor.hotSpot.y)
    }

    /// The real switcher in small, in the chosen style. A pair is two joined previews.
    private func switcher(_ selected: Int) -> some View {
        let preview = CGSize(width: 60, height: 42)
        return HStack(spacing: fullScreen ? 8 : 4) {
            ForEach(Array(desk.order.enumerated()), id: \.element) { index, group in
                VStack(spacing: 4) {
                    HStack(spacing: 1) {
                        ForEach(group, id: \.self) { window($0, preview, scale: 0.65) }
                    }
                    .padding(3)
                    .background(theme.color(\.accent).opacity(index == selected && fullScreen ? 1 : 0),
                                in: RoundedRectangle(cornerRadius: 7))
                    .matchedGeometryEffect(id: index, in: tiles)
                    Text(group.map(\.rawValue).joined(separator: " + "))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(index == selected && !fullScreen ? .black : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(theme.color(\.accent).opacity(index == selected && !fullScreen ? 1 : 0), in: Capsule())
                }
                .scaleEffect(!fullScreen ? 1 : index == selected ? 1.1 : 0.94)
            }
        }
        .background {
            if !fullScreen {  // one card behind all the tiles, gliding to the selected one
                RoundedRectangle(cornerRadius: 7).fill(theme.color(\.accent))
                    .matchedGeometryEffect(id: selected, in: tiles, isSource: false)
            }
        }
        .padding(fullScreen ? 0 : 9)
        .background {
            if !fullScreen {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: Theme.switcher).opacity(0.8))
                    .strokeBorder(.white.opacity(0.2))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .environment(\.colorScheme, .dark)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.black.opacity(fullScreen ? 0.58 : 0))
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
    }
}
