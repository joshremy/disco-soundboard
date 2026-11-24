import Foundation
import Carbon.HIToolbox

private let discoHotKeySignature: OSType = 0x4453_434F // "DSCO"

/// System-wide hotkeys (work while Disco is in the background) via Carbon's
/// RegisterEventHotKey — no Accessibility permission needed. Each sound's key is
/// registered together with a modifier combo (e.g. ⌃⌥Q) so normal typing elsewhere
/// is never intercepted.
@MainActor
final class GlobalHotkeys {
    static let shared = GlobalHotkeys()

    /// Called with the key code of the pressed hotkey.
    var onHotKey: ((UInt16) -> Void)?

    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?


    private init() {}

    func register(keyCodes: [UInt16], modifiers: UInt32) {
        unregisterAll()
        installHandlerIfNeeded()
        for code in Set(keyCodes) {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: discoHotKeySignature, id: UInt32(code))
            let status = RegisterEventHotKey(UInt32(code), modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { registered.append(ref) }
        }
    }

    func unregisterAll() {
        for ref in registered { UnregisterEventHotKey(ref) }
        registered.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == discoHotKeySignature else { return OSStatus(eventNotHandledErr) }
            let code = UInt16(truncatingIfNeeded: hotKeyID.id)
            MainActor.assumeIsolated { GlobalHotkeys.shared.onHotKey?(code) }
            return noErr
        }, 1, &spec, nil, &handler)
    }
}
