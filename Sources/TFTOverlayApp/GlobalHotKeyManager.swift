import Foundation
import Carbon

@MainActor
public final class GlobalHotKeyManager {
    private var hotKeyToggleRef: EventHotKeyRef?
    private var hotKeyScanRef: EventHotKeyRef?
    private var hotKeyHubRef: EventHotKeyRef?
    private var hotKeyGhostRef: EventHotKeyRef?
    private var hotKeyCalibRef: EventHotKeyRef?
    private var hotKeyQuickSearchRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private var onToggle: (() -> Void)?
    private var onScan: (() -> Void)?
    private var onOpenHub: (() -> Void)?
    private var onToggleGhost: (() -> Void)?
    private var onToggleCalib: (() -> Void)?
    private var onToggleQuickSearch: (() -> Void)?

    public static let shared = GlobalHotKeyManager()

    private init() {}

    public func register(
        onToggle: @escaping @MainActor () -> Void,
        onScan: @escaping @MainActor () -> Void,
        onOpenHub: @escaping @MainActor () -> Void,
        onToggleGhost: (@MainActor () -> Void)? = nil,
        onToggleCalib: (@MainActor () -> Void)? = nil,
        onToggleQuickSearch: (@MainActor () -> Void)? = nil
    ) {
        self.onToggle = onToggle
        self.onScan = onScan
        self.onOpenHub = onOpenHub
        self.onToggleGhost = onToggleGhost
        self.onToggleCalib = onToggleCalib
        self.onToggleQuickSearch = onToggleQuickSearch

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
                    case 4: GlobalHotKeyManager.shared.onToggleGhost?()
                    case 5: GlobalHotKeyManager.shared.onToggleCalib?()
                    case 6: GlobalHotKeyManager.shared.onToggleQuickSearch?()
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

        // Option + G -> Toggle Ghost Mode (Click-Through Panel)
        let ghostID = EventHotKeyID(signature: OSType(0x54465434), id: 4)
        RegisterEventHotKey(UInt32(kVK_ANSI_G), UInt32(optionKey), ghostID, GetApplicationEventTarget(), 0, &hotKeyGhostRef)

        // Option + C -> Toggle Interactive HUD Calibrator
        let calibID = EventHotKeyID(signature: OSType(0x54465435), id: 5)
        RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(optionKey), calibID, GetApplicationEventTarget(), 0, &hotKeyCalibRef)

        // Option + K -> Toggle In-Game Quick Command Palette
        let quickID = EventHotKeyID(signature: OSType(0x54465436), id: 6)
        RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(optionKey), quickID, GetApplicationEventTarget(), 0, &hotKeyQuickSearchRef)
    }
}
