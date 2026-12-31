import Carbon.HIToolbox
import Testing
@testable import TwinSnap

@Test func defaultShortcutsAreValid() {
    #expect(Shortcut.pair.problem(as: .pair, other: .switcher) == nil)
    #expect(Shortcut.switcher.problem(as: .switcher, other: .pair) == nil)
    #expect(Shortcut.pair.text == "⌃⌥P")
}

@Test func unusableShortcutsAreRefused() {
    func refused(_ key: Int, _ modifiers: Int, as role: Shortcut.Role) -> Bool {
        let other: Shortcut = role == .pair ? .switcher : .pair
        return Shortcut(key: key, modifiers: modifiers, keyName: "x").problem(as: role, other: other) != nil
    }
    #expect(refused(kVK_ANSI_K, shiftKey, as: .pair))                  // would swallow typing
    #expect(refused(kVK_Tab, cmdKey, as: .switcher))                   // has its own setting
    #expect(refused(kVK_Space, optionKey | shiftKey, as: .switcher))   // Shift goes back
    #expect(refused(kVK_ANSI_Grave, optionKey, as: .switcher))
    #expect(refused(kVK_Tab, optionKey | shiftKey, as: .pair))         // the switcher's back shortcut
    #expect(refused(kVK_ANSI_P, controlKey | optionKey, as: .switcher))
    #expect(!refused(kVK_Space, controlKey, as: .switcher))
}
