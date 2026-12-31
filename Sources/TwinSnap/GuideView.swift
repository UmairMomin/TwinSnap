import SwiftUI

/// The permission steps, in a narrow window that floats beside System Settings.
struct GuideView: View {
    @ObservedObject var model: SettingsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var done = 0
    @State private var glow = false

    private var theme: Theme { model.theme }

    /// What to do, and the thing to look for in System Settings.
    private var steps: [(title: String, look: String, note: String?)] {
        if #available(macOS 27.3, *) {
            [("Click the plus", "+", "Under the list of apps."),
             ("Pick TwinSnap", "TwinSnap", "Under Recently Requested, or in Applications."),
             ("Choose this button", "Override System Protections", "Not “Choose Apps”."),
             ("Confirm", "OK", "On each warning, then Allow and your password.")]
        } else {
            [("Find TwinSnap", "TwinSnap", "In the Accessibility list."),
             ("Switch it on", "On", nil)]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Follow along").font(.system(size: 22, weight: .bold))
            Text("Tick each step as you go. This closes itself when you're done.")
                .font(.system(size: 12))
                .foregroundStyle(theme.color(\.muted))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                card(index, step.title, step.look, step.note)
            }
            Spacer(minLength: 0)
            Label("The warnings list what this access could allow. TwinSnap only moves windows: no reading their contents, "
                  + "no recording your typing, nothing sent anywhere.", systemImage: "lock.shield")
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .background(theme.color(\.on).opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 4)
            HStack {
                Button("Not now") { model.guiding = false }
                Spacer()
                Button("Open System Settings") { model.allow(true) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)  // clears the window buttons
        .padding(.bottom, 12)
        .frame(width: 320, height: 540, alignment: .topLeading)
        .foregroundStyle(theme.color(\.text))
        .background(theme.color(\.paper))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { glow = true }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.refresh() }
    }

    private func card(_ index: Int, _ title: String, _ look: String, _ note: String?) -> some View {
        let ticked = index < done, current = index == done
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.3)) { done = ticked ? index : index + 1 }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(ticked ? "✓" : "\(index + 1)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.isDark ? .black : .white)
                    .frame(width: 22, height: 22)
                    .background(theme.color(\.on), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if !ticked {  // finished steps fold away
                        Text(look)
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(minWidth: 26, minHeight: 22)
                            .background(theme.color(\.tabSelected), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(current ? theme.color(\.on) : theme.color(\.line), lineWidth: current ? 2 : 1))
                            .scaleEffect(current && glow ? 1.05 : 1, anchor: .leading)
                        if let note {
                            Text(note).font(.system(size: 11)).foregroundStyle(theme.color(\.muted))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(theme.color(\.on).opacity(current ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(index + 1): \(title), \(look). \(note ?? "")")
        .accessibilityValue(ticked ? "Done" : "Not done")
    }
}
