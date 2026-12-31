import SwiftUI

enum Setting { case autoPair, commandTab, previews, launchAtLogin }

/// What the window shows. The app owns the real values and pushes them here.
final class SettingsModel: ObservableObject {
    @Published var autoPair = false
    @Published var commandTab = false
    @Published var previews = false
    @Published var launchAtLogin = false
    @Published var accessibility = false
    @Published var welcome = false
    /// On: the window shrinks to the permission steps.
    @Published var guiding = false {
        didSet { if guiding != oldValue { layout(guiding) } }
    }
    var layout: (_ guiding: Bool) -> Void = { _ in }
    @Published var screenRecording = false
    @Published var theme = UserDefaults.standard.string(forKey: "theme").flatMap(Theme.init) ?? .pine {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }
    /// Off: a smoked glass panel. On: the whole screen blurs behind the windows.
    @Published var fullScreenSwitcher = UserDefaults.standard.bool(forKey: "fullScreenSwitcher") {
        didSet { UserDefaults.standard.set(fullScreenSwitcher, forKey: "fullScreenSwitcher") }
    }
    @Published var pairShortcut = Shortcut.saved(.pair)
    @Published var switcherShortcut = Shortcut.saved(.switcher)
    @Published var recording: Shortcut.Role?
    @Published var shortcutError: String?
    var set: (Setting, Bool) -> Void = { _, _ in }
    var record: (Shortcut.Role?) -> Void = { _ in }
    var refresh: () -> Void = {}
    var allow: (_ again: Bool) -> Void = { _ in }

    func use(_ shortcut: Shortcut, for role: Shortcut.Role) {
        shortcut.save(role)
        if role == .pair { pairShortcut = shortcut } else { switcherShortcut = shortcut }
    }

    func binding(_ setting: Setting, _ value: KeyPath<SettingsModel, Bool>) -> Binding<Bool> {
        Binding(get: { self[keyPath: value] }, set: { self.set(setting, $0) })
    }
}

/// One entry of the quick guide: a short line for the list, the full text beside the demo, the keys to press.
struct Guide: Identifiable {
    let id: Demo
    let title: String
    let short: String
    let text: String
    let keys: [String]

    static func pairing(_ shortcut: Shortcut) -> [Guide] {
        [
        Guide(id: .pair, title: "Pair two windows", short: "Focus a window and press the shortcut.",
              text: "Focus a window and press the shortcut. Clicking either one brings both up.", keys: shortcut.symbols),
        Guide(id: .snap, title: "Snap to pair", short: "Two windows that fill the screen pair by themselves.",
              text: "With auto-pair on, drag to the edge and let go. The two windows now come forward together.", keys: []),
        Guide(id: .divider, title: "Resize together", short: "Drag the divider. Any split stays paired.",
              text: "Drag the divider between them. Any split stays paired.", keys: []),
        Guide(id: .unpair, title: "Unpair", short: "Move one away, minimise it, or press again.",
              text: "Minimise a window, move it out of the split, or press the shortcut again.", keys: shortcut.symbols),
        ]
    }

    static func switching(commandTab: Bool, shortcut: Shortcut) -> [Guide] {
        let held = commandTab ? "⌘" : shortcut.held
        let key = commandTab ? "⇥" : shortcut.keyName
        let name = key == "⇥" ? "Tab" : key
        return [
            Guide(id: .forward, title: "Switch windows", short: "\(name) to move and release, or click.",
                  text: "Hold \(held), press \(name) to move, release to switch. Or click a window.", keys: [held, key]),
            Guide(id: .back, title: "Go back", short: "Press ` or add Shift.",
                  text: "While the switcher is open, press ` or add Shift.", keys: [held, key, "`"]),
            Guide(id: .cancel, title: "Cancel", short: "Press Esc before releasing.",
                  text: "Press Esc before releasing. You stay where you were.", keys: [held, key, "esc"]),
        ]
    }
}

/// Split like a pair of windows: settings on the left, the demo they belong to on the right.
struct SettingsView: View {
    enum Tab: String, CaseIterable { case pairing = "Pairing", switcher = "Switcher", theme = "Theme", general = "General" }

    @ObservedObject var model: SettingsModel
    @State var tab = Tab.pairing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var demo = Demo.pair
    @State private var pressed: Set<String> = []
    @Namespace private var rows

    private var theme: Theme { model.theme }

    private var guides: [Guide] {
        switch tab {
        case .pairing: Guide.pairing(model.pairShortcut)
        case .switcher, .theme: Guide.switching(commandTab: model.commandTab, shortcut: model.switcherShortcut)
        case .general: []
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            settings
                .padding(.horizontal, 22)
                .padding(.top, 48)  // clears the window buttons
                .frame(width: 360, height: 540, alignment: .top)
                .foregroundStyle(theme.color(\.text))
                .background(theme.color(\.paper))
            stage
                .padding(24)
                .frame(width: 400, height: 540)
                .foregroundStyle(theme.color(\.panelText))
                .background(theme.color(\.panel))
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .onChange(of: tab) {
            demo = guides.first?.id ?? .pair
            model.record(nil)
        }
        .onAppear { demo = guides.first?.id ?? .pair }
        // Permissions change in System Settings, outside this window.
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.refresh() }
    }

    // MARK: - Left

    private var settings: some View {
        VStack(spacing: 20) {
            tabs
            switch tab {
            case .pairing:
                toggle("Auto-pair split windows", "When you snap them side by side or stacked.",
                       model.binding(.autoPair, \.autoPair))
                guideList
            case .switcher:
                toggle("Use Command+Tab", "Replaces the macOS switcher. \(model.switcherShortcut.text) always works.",
                       model.binding(.commandTab, \.commandTab))
                toggle("Show window previews", "Needs Screen Recording. Otherwise icons are shown.",
                       model.binding(.previews, \.previews))
                toggle("Full screen switcher", "Blurs the whole screen instead of showing a panel.",
                       $model.fullScreenSwitcher)
                guideList
            case .theme:
                list(Theme.allCases, id: \.self) { themeRow($0) }
            case .general:
                toggle("Start at login", "Opens quietly in the menu bar when your Mac starts.",
                       model.binding(.launchAtLogin, \.launchAtLogin))
                shortcut("Pair shortcut", "Pairs or unpairs the focused window.", .pair, model.pairShortcut)
                shortcut("Switcher shortcut", "Add Shift to go back.", .switcher, model.switcherShortcut)
                if let error = model.shortcutError {
                    Text(error).font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: 0) {
                    permission(Access.name, "Required to see, pair and switch windows.",
                               granted: model.accessibility, pane: "Privacy_Accessibility")
                    permission("Screen Recording", "Optional, for previews. Reopen TwinSnap after allowing.",
                               granted: model.screenRecording, pane: "Privacy_ScreenCapture")
                }
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    Text(item.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 13)
                        .frame(height: 30)
                        .background(tab == item ? theme.color(\.tabSelected) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.color(\.tabs), in: RoundedRectangle(cornerRadius: 11))
    }

    private var guideList: some View {
        VStack(spacing: 2) {
            line  // the rows below explain, they are not settings
            Text("Quick guide")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.color(\.muted))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            ForEach(guides) { guide in
                choice(guide.title, selected: demo == guide.id) { show(guide.id) } content: {
                    labels(guide.title, guide.short)
                }
                .background {
                    if demo == guide.id {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(theme.color(\.on).opacity(0.13))
                            .matchedGeometryEffect(id: "selected", in: rows)  // glides from row to row
                            .padding(.horizontal, -12)  // the text stays in line with the settings above
                    }
                }
            }
        }
    }

    private func show(_ next: Demo) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { demo = next }
    }

    /// The guide plays through by itself and starts over after the last demo.
    private func showNext() {
        guard let index = guides.firstIndex(where: { $0.id == demo }) else { return }
        show(guides[(index + 1) % guides.count].id)
    }

    private func themeRow(_ item: Theme) -> some View {
        choice(item.name, selected: theme == item) { model.theme = item } content: {
            HStack(spacing: 0) {
                item.color(\.paper)
                item.color(\.panel)
            }
            .overlay(Circle().fill(item.color(\.accent)).frame(width: 10, height: 10))
            .frame(width: 44, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.color(\.line)))
            Text(item.name).font(.system(size: 14, weight: .semibold))
            Spacer()
            if theme == item { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
        }
    }

    private func list<Item, ID: Hashable, Row: View>(_ items: [Item], id: KeyPath<Item, ID>,
                                                     @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        VStack(spacing: 0) {
            ForEach(items, id: id) { item in
                line
                row(item)
            }
        }
    }

    private var line: some View { theme.color(\.line).frame(height: 1) }

    private func choice(_ title: String, selected: Bool, _ action: @escaping () -> Void,
                        @ViewBuilder content: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 12) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func labels(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(text).font(.system(size: 12)).foregroundStyle(theme.color(\.muted))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toggle(_ title: String, _ text: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            labels(title, text)
            Spacer(minLength: 0)
            Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden().tint(theme.color(\.on))
        }
    }

    private func shortcut(_ title: String, _ text: String, _ role: Shortcut.Role, _ value: Shortcut) -> some View {
        let recording = model.recording == role
        return HStack(spacing: 12) {
            labels(title, recording ? "Press the new keys, or Esc." : text)
            Spacer(minLength: 0)
            Button(recording ? "Recording…" : value.text) { model.record(role) }
                .accessibilityLabel("\(title): \(value.text). Change")
        }
    }

    private func permission(_ title: String, _ text: String, granted: Bool, pane: String) -> some View {
        VStack(spacing: 0) {
            line
            HStack(spacing: 12) {
                labels(title, text)
                Spacer(minLength: 0)
                if granted {
                    Text("Allowed").font(.system(size: 13, weight: .semibold))
                } else {
                    Button(pane == "Privacy_Accessibility" ? "Set up…" : "Open Settings…") {
                        if pane == "Privacy_Accessibility" {
                            model.welcome = true
                            model.guiding = true
                            model.allow(true)
                        } else {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
                        }
                    }
                }
            }
            .padding(.vertical, 13)
        }
    }

    // MARK: - Right

    private var stage: some View {
        let guide = guides.first { $0.id == demo }
        return VStack(alignment: .leading, spacing: 20) {
            if let guide {
                ZStack {  // the old and new demo fade over each other
                    DemoView(demo: demo, keys: guide.keys, theme: theme, fullScreen: model.fullScreenSwitcher, pressed: $pressed,
                             onFinish: tab == .theme ? nil : showNext)
                        .id("\(tab) \(demo)")
                        .transition(.opacity)
                }
            }
            ZStack(alignment: .topLeading) {
                caption(guide).id("\(tab) \(demo)").transition(.opacity)
            }
            // Room for two lines, so the demo stays put when the text changes.
            .frame(height: guide == nil ? nil : 156, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caption(_ guide: Guide?) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Text(tab == .theme ? theme.name : guide?.title ?? "General").font(.system(size: 26, weight: .bold))
                Text(tab == .theme ? "This window and the demos use it. The switcher takes its accent colour."
                     : guide?.text ?? "\(Access.name) lets TwinSnap see, pair and switch windows. Screen Recording is only for previews.")
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .foregroundStyle(theme.color(\.panelMuted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ForEach(guide?.keys ?? [], id: \.self) { key in
                    let down = pressed.contains(key)
                    Text(key)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(down ? .black : .white)
                        .padding(.horizontal, 9)
                        .frame(minWidth: 34, minHeight: 34)
                        .background(down ? theme.color(\.accent) : .white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        .scaleEffect(down ? 0.92 : 1)
                }
            }
            .frame(height: 34)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
