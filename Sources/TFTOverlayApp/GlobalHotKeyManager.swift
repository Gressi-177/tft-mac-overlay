import Foundation
import Carbon

@MainActor
public final class GlobalHotKeyManager {
    private var hotKeyToggleRef: EventHotKeyRef?
    private var hotKeyScanRef: EventHotKeyRef?
    private var hotKeyHubRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private var onToggle: (() -> Void)?
    private var onScan: (() -> Void)?
    private var onOpenHub: (() -> Void)?

    public static let shared = GlobalHotKeyManager()

    private init() {}

    public func register(
        onToggle: @escaping @MainActor () -> Void,
        onScan: @escaping @MainActor () -> Void,
        onOpenHub: @escaping @MainActor () -> Void
    ) {
        self.onToggle = onToggle
        self.onScan = onScan
        self.onOpenHub = onOpenHub

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if status == noErr {
                let id = hotKeyID.id
                Task { @MainActor in
                    switch id {
                    case 1: GlobalHotKeyManager.shared.onToggle?()
                    case 2: GlobalHotKeyManager.shared.onScan?()
                    case 3: GlobalHotKeyManager.shared.onOpenHub?()
                    default: break
                    }
                }
            }
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &eventHandlerRef)

        // Option + T -> Toggle Collapse/Expand Overlay
        let toggleID = EventHotKeyID(signature: OSType(0x54465431), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(optionKey), toggleID, GetApplicationEventTarget(), 0, &hotKeyToggleRef)

        // Option + S -> Instant OCR Scan
        let scanID = EventHotKeyID(signature: OSType(0x54465432), id: 2)
        RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(optionKey), scanID, GetApplicationEventTarget(), 0, &hotKeyScanRef)

        // Option + M -> Open Meta Hub & Playbook Studio
        let hubID = EventHotKeyID(signature: OSType(0x54465433), id: 3)
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(optionKey), hubID, GetApplicationEventTarget(), 0, &hotKeyHubRef)
    }
}
