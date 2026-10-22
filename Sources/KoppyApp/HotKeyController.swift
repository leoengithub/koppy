import Carbon
import Foundation

@MainActor
final class HotKeyController {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                  eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let controller = Unmanaged<HotKeyController>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { controller.action() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32) -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        let id = EventHotKeyID(signature: OSType(0x4B4F5059), id: 1) // KOPY
        return RegisterEventHotKey(keyCode, modifiers, id,
                                   GetEventDispatcherTarget(), 0, &hotKey) == noErr
    }
}

// Carbon virtual key codes for physical letter keys.
let letterKeyCodes: [(String, UInt32)] = [
    ("A", 0), ("B", 11), ("C", 8), ("D", 2), ("E", 14), ("F", 3),
    ("G", 5), ("H", 4), ("I", 34), ("J", 38), ("K", 40), ("L", 37),
    ("M", 46), ("N", 45), ("O", 31), ("P", 35), ("Q", 12), ("R", 15),
    ("S", 1), ("T", 17), ("U", 32), ("V", 9), ("W", 13), ("X", 7),
    ("Y", 16), ("Z", 6)
]
