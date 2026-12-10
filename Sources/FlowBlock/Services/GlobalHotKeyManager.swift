import AppKit
import Carbon.HIToolbox
import FlowBlockCore

@MainActor
public final class GlobalHotKeyManager {
    private nonisolated(unsafe) var hotKeyRef: EventHotKeyRef?
    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private var callback: (@MainActor () -> Void)?

    public init() {}

    public func register(preset: HotKeyPreset, onTrigger: @escaping @MainActor () -> Void) {
        unregister()
        self.callback = onTrigger

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyCallback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
        guard status == noErr else { return }

        let (keyCode, modifiers) = carbonParams(for: preset)
        let hotKeyID = EventHotKeyID(signature: 0x464C424B, id: 1) // 'FLBK'
        RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    private func handleHotKeyPressed() {
        callback?()
    }

    private func carbonParams(for preset: HotKeyPreset) -> (UInt32, UInt32) {
        switch preset {
        case .optionSpace:
            return (UInt32(kVK_Space), UInt32(optionKey))
        case .optionShiftSpace:
            return (UInt32(kVK_Space), UInt32(optionKey | shiftKey))
        case .controlSpace:
            return (UInt32(kVK_Space), UInt32(controlKey))
        case .commandShiftK:
            return (UInt32(kVK_ANSI_K), UInt32(cmdKey | shiftKey))
        }
    }

    private nonisolated static let hotKeyCallback: EventHandlerUPP = { _, _, userData in
        guard let userData else { return noErr }
        let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        Task { @MainActor in
            manager.handleHotKeyPressed()
        }
        return noErr
    }
}
