import AppKit
import Carbon.HIToolbox

/// A global shortcut the user can change. `modifiers` is the Carbon mask that hot keys are registered with.
struct Shortcut: Codable, Equatable {
    enum Role: String { case pair = "pairShortcut", switcher = "switcherShortcut" }

    var key: Int
    var modifiers: Int
    var keyName: String

    static let pair = Shortcut(key: kVK_ANSI_P, modifiers: controlKey | optionKey, keyName: "P")
    static let switcher = Shortcut(key: kVK_Tab, modifiers: optionKey, keyName: "⇥")

    private static let symbolOrder = [(controlKey, "⌃", NSEvent.ModifierFlags.control), (optionKey, "⌥", .option),
                                      (shiftKey, "⇧", .shift), (cmdKey, "⌘", .command)]

    /// The modifiers alone, e.g. "⌃⌥".
    var held: String { Self.symbolOrder.filter { modifiers & $0.0 != 0 }.map(\.1).joined() }
    var symbols: [String] { held.map(String.init) + [keyName] }
    var text: String { symbols.joined() }
    var flags: NSEvent.ModifierFlags {
        Self.symbolOrder.reduce(into: []) { if modifiers & $1.0 != 0 { $0.insert($1.2) } }
    }

    init(key: Int, modifiers: Int, keyName: String) {
        (self.key, self.modifiers, self.keyName) = (key, modifiers, keyName)
    }

    init(_ event: NSEvent) {
        key = Int(event.keyCode)
        modifiers = Self.symbolOrder.reduce(0) { event.modifierFlags.contains($1.2) ? $0 | $1.0 : $0 }
        let named = [kVK_Tab: "⇥", kVK_Space: "Space", kVK_Return: "↩", kVK_Delete: "⌫", kVK_Escape: "esc",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                     kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                     kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        keyName = named[key] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? "?"
    }

    /// Why this cannot be used for `role` next to the other shortcut, or nil if it can.
    func problem(as role: Role, other: Shortcut) -> String? {
        if modifiers & (controlKey | optionKey | cmdKey) == 0 { return "Include Control, Option or Command." }
        if key == kVK_Tab && modifiers & ~shiftKey == cmdKey { return "For Command+Tab, use its switch on the Switcher tab." }
        if role == .switcher {
            if modifiers & shiftKey != 0 { return "Leave out Shift. It goes back in the switcher." }
            if key == kVK_ANSI_Grave || key == kVK_Escape { return "The switcher already uses that key." }
        }
        // The switcher also takes its shortcut with Shift added.
        let (pair, switcher) = role == .pair ? (self, other) : (other, self)
        if pair.key == switcher.key && pair.modifiers & ~shiftKey == switcher.modifiers {
            return "Your other shortcut uses that."
        }
        return nil
    }

    static func saved(_ role: Role) -> Shortcut {
        UserDefaults.standard.data(forKey: role.rawValue).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            ?? (role == .pair ? pair : switcher)
    }

    func save(_ role: Role) {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: role.rawValue)
    }
}
