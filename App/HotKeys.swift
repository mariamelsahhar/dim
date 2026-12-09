import Foundation
import Carbon

/// Global keyboard shortcuts (work from any app):
///   ⌃⌥P  start / pause
///   ⌃⌥→  skip to next
///   ⌃⌥R  restart current
enum HotKeys {
    private static var refs: [EventHotKeyRef?] = []
    private static var handlerInstalled = false

    static let list: [(keys: String, action: String)] = [
        ("⌃⌥P", "start / pause"),
        ("⌃⌥→", "skip to next"),
        ("⌃⌥R", "restart current"),
    ]

    static func setEnabled(_ on: Bool) {
        unregister()
        if on { register() }
    }

    private static func register() {
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                  EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hk)
                DispatchQueue.main.async {
                    switch hk.id {
                    case 1: TimerEngine.shared.toggle()
                    case 2: TimerEngine.shared.skip()
                    case 3: TimerEngine.shared.reset()
                    default: break
                    }
                }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        let mods = UInt32(controlKey | optionKey)
        for (id, key) in [(1, kVK_ANSI_P), (2, kVK_RightArrow), (3, kVK_ANSI_R)] {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x504F4D4F) /* 'POMO' */, id: UInt32(id))
            RegisterEventHotKey(UInt32(key), mods, hkID, GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }

    private static func unregister() {
        for r in refs { if let r = r { UnregisterEventHotKey(r) } }
        refs = []
    }
}
