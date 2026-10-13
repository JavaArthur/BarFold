import AppKit
import Carbon

final class HotKey {
    private var reference: EventHotKeyRef?
    private var registered: (key: UInt32, modifiers: UInt32)?
    private var serial: UInt32 = 0
    private var handler: EventHandlerRef?
    var action: (() -> Void)?
    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let data, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == 0x42464f4c else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue()
            owner.action?()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    @discardableResult func register(key: UInt32, modifiers: UInt32, enabled: Bool) -> Bool {
        guard enabled else {
            if let reference { UnregisterEventHotKey(reference) }
            reference = nil; registered = nil; return true
        }
        if let registered, registered.key == key, registered.modifiers == modifiers { return true }
        serial &+= 1
        let id = EventHotKeyID(signature: 0x42464f4c, id: serial)
        var next: EventHotKeyRef?
        guard RegisterEventHotKey(key, modifiers, id, GetApplicationEventTarget(), 0, &next) == noErr else { return false }
        if let reference { UnregisterEventHotKey(reference) }
        reference = next; registered = (key, modifiers); return true
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}
