import Carbon
import Cocoa

/// System-wide shortcuts through Carbon's RegisterEventHotKey: no permission needed.
final class HotKeys {
    static let shared = HotKeys()
    private var actions: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var next: UInt32 = 1

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            DispatchQueue.main.async { HotKeys.shared.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// `key`: a virtual key code (kVK_ANSI_V); `mods`: cmdKey | shiftKey ...
    @discardableResult
    func register(key: Int, mods: Int, _ action: @escaping () -> Void) -> Bool {
        let id = next; next += 1
        var ref: EventHotKeyRef?
        let err = RegisterEventHotKey(UInt32(key), UInt32(mods), EventHotKeyID(signature: OSType(0x4445_534B), id: id),
                                      GetApplicationEventTarget(), 0, &ref)
        guard err == noErr, let ref else { return false }
        refs.append(ref)
        actions[id] = action
        return true
    }
}
