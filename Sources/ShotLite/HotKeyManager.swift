import Carbon
import Foundation
import os
import ShotLiteCore

/// Ultra-lightweight Carbon global hotkey manager:
/// 0% idle CPU, zero background threads, and requires NO Accessibility permission.
/// Uses `GetEventDispatcherTarget()` lazily after `NSApplication` finishes launching so global
/// shortcuts fire reliably in `.accessory` / `LSUIElement` apps across modern macOS releases.
@MainActor
final class HotKeyManager {
    enum Action: UInt32, CaseIterable {
        case captureArea = 1
        case captureFullScreen = 2
        case captureOCR = 3
    }

    private static let signature: OSType = 0x53484C54 // 'SHLT'
    private static let logger = Logger(subsystem: "com.mert.ShotLite", category: "HotKey")

    private nonisolated(unsafe) var eventHandlerRef: EventHandlerRef?
    private nonisolated(unsafe) var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private(set) var lastStatuses: [Action: OSStatus] = [:]

    init() {
        // Deliberately do NOT install the Carbon handler here: AppDelegate.init runs
        // before `NSApplication.setActivationPolicy` and `app.run()`. Install lazily on first register.
    }

    func isRegistered(_ action: Action) -> Bool {
        hotKeyRefs[action.rawValue] != nil && eventHandlerRef != nil
    }

    var activeCount: Int {
        eventHandlerRef != nil ? hotKeyRefs.count : 0
    }

    @discardableResult
    func register(action: Action, spec: HotKeySpec, handler: @escaping () -> Void) -> Bool {
        unregister(action: action)
        guard spec.isValid else {
            lastStatuses[action] = OSStatus(paramErr)
            return false
        }
        guard ensureHandlerInstalled() else {
            lastStatuses[action] = OSStatus(eventNotHandledErr)
            return false
        }

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            spec.keyCode,
            spec.carbonModifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        lastStatuses[action] = status

        guard status == noErr, let validRef = ref else {
            Self.logger.error("Failed to register hotkey \(spec.displayString, privacy: .public) for action \(action.rawValue): OSStatus \(status)")
            return false
        }

        hotKeyRefs[action.rawValue] = validRef
        handlers[action.rawValue] = handler
        Self.logger.notice("Registered global hotkey \(spec.displayString, privacy: .public) for action \(action.rawValue)")
        return true
    }

    func unregister(action: Action) {
        if let ref = hotKeyRefs.removeValue(forKey: action.rawValue) {
            UnregisterEventHotKey(ref)
        }
        handlers.removeValue(forKey: action.rawValue)
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        handlers.removeAll()
        lastStatuses.removeAll()
    }

    @discardableResult
    private func ensureHandlerInstalled() -> Bool {
        if eventHandlerRef != nil {
            return true
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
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
            guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }

            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            let id = hotKeyID.id
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    manager.dispatch(id: id)
                }
            } else {
                DispatchQueue.main.async {
                    manager.dispatch(id: id)
                }
            }
            return noErr
        }

        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            callback,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
        if status != noErr {
            Self.logger.error("InstallEventHandler(GetEventDispatcherTarget()) failed: OSStatus \(status)")
            return false
        }
        return eventHandlerRef != nil
    }

    private func dispatch(id: UInt32) {
        handlers[id]?()
    }

    deinit {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }
}
