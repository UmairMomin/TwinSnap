import Carbon.HIToolbox

private var actions: [UInt32: () -> Void] = [:]
private var ids: [EventHotKeyRef: UInt32] = [:]
private var handlerInstalled = false
private var lastID: UInt32 = 0

/// A global shortcut. Nil if the system refuses it. Release it with `unregisterHotKey`.
func registerHotKey(_ key: Int, _ modifiers: Int, action: @escaping () -> Void) -> EventHotKeyRef? {
    if !handlerInstalled {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            actions[id.id]?()
            return noErr
        }, 1, &event, nil, nil)
        handlerInstalled = true
    }
    lastID += 1
    var ref: EventHotKeyRef?
    let id = EventHotKeyID(signature: OSType(0x5457_534E), id: lastID)  // "TWSN"
    guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr
    else { return nil }
    actions[lastID] = action
    if let ref { ids[ref] = lastID }
    return ref
}

func unregisterHotKey(_ ref: EventHotKeyRef) {
    UnregisterEventHotKey(ref)
    if let id = ids.removeValue(forKey: ref) { actions[id] = nil }
}
