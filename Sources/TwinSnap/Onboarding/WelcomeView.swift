import SwiftUI

/// The welcome until the user has been through it, the settings afterwards.
struct RootView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        ZStack {
            if model.guiding {
                GuideView(model: model)
            } else if model.welcome {
                WelcomeView(model: model).transition(.opacity)
            } else {
                SettingsView(model: model).transition(.opacity)
            }
        }
        .preferredColorScheme(model.theme.isDark ? .dark : .light)
    }
}

/// First run: says why Accessibility is needed, and asks only when the button is clicked.
struct WelcomeView: View {
    @ObservedObject var model: SettingsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var theme: Theme { model.theme }
    private var granted: Bool { model.accessibility }

    var body: some View {
        HStack(spacing: 0) {
            words
                .padding(.horizontal, 28)
                .padding(.top, 52)  // clears the window buttons
                .padding(.bottom, 24)
                .frame(width: 360, height: 540, alignment: .topLeading)
                .foregroundStyle(theme.color(\.text))
                .background(theme.color(\.paper))
            TwinStage(theme: theme, paired: granted)
                .frame(width: 400, height: 540)
                .background(theme.color(\.panel))
        }
        .onAppear { shown = true }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.refresh() }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 18) {
            arrive(0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(granted ? "You're all set" : "Meet your twins").font(.system(size: 28, weight: .bold))
                    Text(granted ? "TwinSnap lives in your menu bar. Next, a quick guide shows you around."
                         : "Two windows that stick together, and a faster way to switch between all of them.")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.color(\.muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            arrive(1) { row("rectangle.split.2x1", "Pair windows", "Click one and both come forward.") }
            arrive(2) { row("square.stack", "Switch fast", "\(model.switcherShortcut.text) shows every window.") }
            arrive(3) {
                row("lock.shield", "What about your data?",
                    "macOS will warn that TwinSnap could do anything. It only finds, moves and raises windows. "
                    + "It doesn't read their contents or record your typing. Nothing leaves your Mac, previews included.")
            }
            Spacer(minLength: 0)
            arrive(4) { action }
            arrive(5) {
                HStack {
                    Text("Start at login").font(.system(size: 12))
                    Spacer()
                    Toggle("Start at login", isOn: model.binding(.launchAtLogin, \.launchAtLogin))
                        .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(theme.color(\.on))
                }
                .foregroundStyle(theme.color(\.muted))
            }
        }
    }

    private var action: some View {
        VStack(spacing: 8) {
            Button {
                if granted {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) { model.welcome = false }
                } else {
                    model.guiding = true
                    model.allow(false)
                }
            } label: {
                Text(granted ? "Start using TwinSnap" : "Allow access")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.isDark ? .black : .white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(theme.color(\.on), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            Text(granted ? "Access allowed." : "We'll show you each step. You can remove it any time.")
                .font(.system(size: 11))
                .foregroundStyle(theme.color(\.muted))
        }
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.color(\.on))
                .frame(width: 32, height: 32)
                .background(theme.color(\.on).opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(theme.color(\.muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Slides in from the left, one after another.
    private func arrive(_ index: Int, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(x: shown || reduceMotion ? 0 : -24)
            .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.15 + Double(index) * 0.09), value: shown)
    }
}

/// The logo's twins, alive: they bob, blink and watch the pointer, hop when clicked,
/// and snap together with a shower of little windows once access is granted.
private struct TwinStage: View {
    let theme: Theme
    let paired: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var born = Date()
    @State private var pairedAt: Date?
    @State private var hops: [Date] = [.distantPast, .distantPast]
    @State private var pointer: CGPoint?

    private let scale: CGFloat = 3.2

    var body: some View {
        // Read here, not only inside the Canvas, or SwiftUI never redraws with the new values.
        let (snapped, jumps, mouse) = (pairedAt, hops, pointer)
        return TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { context, size in
                draw(&context, size, timeline.date, pairedAt: snapped, hops: jumps, pointer: mouse)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let point) = phase { pointer = point } else { pointer = nil }
        }
        .onTapGesture { point in hops[point.x < 200 ? 0 : 1] = Date() }
        .onAppear { if paired { pairedAt = Date() } }
        .onChange(of: paired) { pairedAt = paired ? Date() : nil }
        .accessibilityElement()
        .accessibilityLabel(paired ? "The twins are paired" : "Two twins waiting to be paired")
    }

    /// 0 to 1 with a small overshoot.
    private func spring(_ t: Double) -> Double {
        let x = min(max(t, 0), 1) - 1
        return 1 + 2.7 * x * x * x + 1.7 * x * x
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, _ now: Date,
                      pairedAt: Date?, hops: [Date], pointer: CGPoint?) {
        let age = reduceMotion ? 10 : now.timeIntervalSince(born)
        let since = pairedAt.map { reduceMotion ? 10 : now.timeIntervalSince($0) }
        let together = since.map { spring($0 / 0.6) } ?? 0
        let accent = theme.color(\.accent), light = theme.color(\.panelText)
        // Where the logo's 100-point grid sits.
        let origin = CGPoint(x: size.width / 2 - 50 * scale, y: size.height / 2 - 55 * scale)

        for (index, mirrored) in [false, true].enumerated() {
            let side: CGFloat = mirrored ? 1 : -1
            let entrance = 1 - spring((age - 0.2) / 0.9)  // flies in from its own edge
            let apart = 34 * (1 - together) + 260 * entrance
            let hop = now.timeIntervalSince(hops[index])
            let jump = hop < 0.5 ? sin(hop / 0.5 * .pi) * 34 : 0
            let bob = reduceMotion ? 0 : sin(age * 2 + Double(index) * .pi) * 5 * (1 - together * 0.6)
            let offset = CGPoint(x: origin.x + side * apart, y: origin.y + bob - jump)
            let place = CGAffineTransform(translationX: offset.x, y: offset.y).scaledBy(x: scale, y: scale)

            // The shadow stays on the floor and shrinks as its twin jumps.
            let width = 90 - jump
            context.fill(Path(ellipseIn: CGRect(x: origin.x + side * apart + (50 + side * 22) * scale - width / 2,
                                                y: origin.y + 88 * scale, width: width, height: 12)),
                         with: .color(.black.opacity(0.22)))

            let color = mirrored ? accent : light
            context.fill(Path(Logo.body(mirrored: mirrored)).applying(place), with: .color(color))

            let blink = !reduceMotion && (age + Double(index) * 1.3).truncatingRemainder(dividingBy: 3.7) < 0.12
            for eye in Logo.eyes(mirrored: mirrored) {
                let centre = eye.applying(place)
                // Towards the pointer, or else at each other.
                let target = pointer ?? CGPoint(x: size.width / 2, y: centre.y)
                let dx = target.x - centre.x, dy = target.y - centre.y
                let reach = min(hypot(dx, dy), 4) / max(hypot(dx, dy), 1)
                let radius = 3.4 * scale
                if since != nil {  // happy closed eyes
                    var arc = Path()
                    arc.addArc(center: CGPoint(x: centre.x, y: centre.y + 4), radius: radius * 0.8,
                               startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                    context.stroke(arc, with: .color(theme.color(\.panel)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                } else {
                    let height = blink ? 3 : radius * 2
                    context.fill(Path(ellipseIn: CGRect(x: centre.x - radius + dx * reach,
                                                        y: centre.y - height / 2 + dy * reach,
                                                        width: radius * 2, height: height)),
                                 with: .color(theme.color(\.panel)))
                }
            }
        }

        guard let since else {
            let text = Text("Psst. Click one of us.").font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.color(\.panelMuted))
            context.opacity = min(max(age - 1.8, 0), 1)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height - 60))
            return
        }

        // The snap lines pop out as the twins meet.
        let pop = spring((since - 0.35) / 0.4)
        if since > 0.35 {
            let place = CGAffineTransform(translationX: origin.x, y: origin.y - (1 - pop) * -20).scaledBy(x: scale, y: scale)
            context.stroke(Path(Logo.snapLines).applying(place), with: .color(accent),
                           style: StrokeStyle(lineWidth: 4.5 * scale * pop, lineCap: .round))
        }

        // Little windows burst out and fall.
        let flight = since - 0.4
        guard !reduceMotion, flight > 0, flight < 2.2 else { return }
        for i in 0..<36 {
            let angle = Double(i) * 2.399  // golden angle: an even spread without randomness
            let speed = 110 + Double(i * 47 % 130)
            var piece = context
            piece.opacity = 1 - flight / 2.2
            piece.translateBy(x: size.width / 2 + cos(angle) * speed * flight,
                              y: origin.y + 45 * scale + sin(angle) * speed * flight + 170 * flight * flight)
            piece.rotate(by: .radians(flight * Double(i % 7 - 3)))
            let window = CGRect(x: -7, y: -5, width: 14, height: 10)
            piece.fill(Path(roundedRect: window, cornerRadius: 2), with: .color(i % 2 == 0 ? accent : light))
            piece.fill(Path(CGRect(x: -5, y: -3, width: 10, height: 1.5)), with: .color(theme.color(\.panel)))
        }
    }
}
