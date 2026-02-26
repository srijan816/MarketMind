//
//  HotkeyManager.swift
//  MarketMind
//
//  Global hotkey registration using Carbon APIs
//

import Carbon
import AppKit
import Foundation

@MainActor
final class HotkeyManager {

    typealias HotkeyAction = @MainActor () -> Void
    private static let axTrustedCheckOptionPromptKey = "AXTrustedCheckOptionPrompt"
    private static let hotkeyTraceEnabled = ProcessInfo.processInfo.environment["MARKETMIND_HOTKEY_TRACE"] == "1"

    // Registered hotkeys
    private var hotkeys: [(id: EventHotKeyID, ref: EventHotKeyRef?, action: HotkeyAction)] = []
    private static var shared: HotkeyManager?

    // Hotkey definitions
    enum Hotkey: CaseIterable {
        case generatePrompt     // ⌘⇧Space - Open context builder
        case forceCapture       // ⌘⇧C - Capture current selection
        case decisionJournal    // ⌘⇧D - Open decision journal
        case generateTTS        // ⌘⇧F - Generate TTS from last entry
        case generateBrief      // ⌘⇧B - Force generate morning brief
        case searchHistory      // ⌘⇧S - Open search

        var keyCode: UInt32 {
            switch self {
            case .generatePrompt: return UInt32(kVK_Space)
            case .forceCapture: return UInt32(kVK_ANSI_C)
            case .decisionJournal: return UInt32(kVK_ANSI_D)
            case .generateTTS: return UInt32(kVK_ANSI_F)
            case .generateBrief: return UInt32(kVK_ANSI_B)
            case .searchHistory: return UInt32(kVK_ANSI_S)
            }
        }

        var modifiers: UInt32 {
            // ⌘⇧ (Command + Shift) for all hotkeys
            return UInt32(cmdKey | shiftKey)
        }

        var displayString: String {
            switch self {
            case .generatePrompt: return "⌘⇧Space"
            case .forceCapture: return "⌘⇧C"
            case .decisionJournal: return "⌘⇧D"
            case .generateTTS: return "⌘⇧F"
            case .generateBrief: return "⌘⇧B"
            case .searchHistory: return "⌘⇧S"
            }
        }

        var description: String {
            switch self {
            case .generatePrompt: return "Open context builder"
            case .forceCapture: return "Capture current selection"
            case .decisionJournal: return "Legacy action (disabled)"
            case .generateTTS: return "Convert latest capture to audio"
            case .generateBrief: return "Legacy action (disabled)"
            case .searchHistory: return "Open context search"
            }
        }
    }

    // Action callbacks
    var onGeneratePrompt: HotkeyAction?
    var onForceCapture: HotkeyAction?
    var onDecisionJournal: HotkeyAction?
    var onGenerateTTS: HotkeyAction?
    var onGenerateBrief: HotkeyAction?
    var onSearchHistory: HotkeyAction?

    init() {
        HotkeyManager.shared = self
        installEventHandler()
    }

    /// Call this before the object is deallocated
    func cleanup() {
        unregisterAll()
    }

    // MARK: - Registration

    /// Register all hotkeys
    func registerAllHotkeys() {
        for hotkey in Hotkey.allCases {
            let action: HotkeyAction? = {
                switch hotkey {
                case .generatePrompt: return onGeneratePrompt
                case .forceCapture: return onForceCapture
                case .decisionJournal: return onDecisionJournal
                case .generateTTS: return onGenerateTTS
                case .generateBrief: return onGenerateBrief
                case .searchHistory: return onSearchHistory
                }
            }()

            if let action = action {
                register(keyCode: hotkey.keyCode, modifiers: hotkey.modifiers, action: action)
            }
        }
    }

    /// Register a single hotkey
    func register(keyCode: UInt32, modifiers: UInt32, action: @escaping HotkeyAction) {
        let id = EventHotKeyID(
            signature: OSType(0x4D4D4D44), // "MMMD" - MarketMind
            id: UInt32(hotkeys.count)
        )

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        if status == noErr {
            hotkeys.append((id: id, ref: ref, action: action))
            if Self.hotkeyTraceEnabled {
                print("HotkeyManager: Registered hotkey with keyCode \(keyCode)")
            }
        } else {
            print("HotkeyManager: Failed to register hotkey with keyCode \(keyCode), status: \(status)")
        }
    }

    /// Unregister all hotkeys
    func unregisterAll() {
        for hotkey in hotkeys {
            if let ref = hotkey.ref {
                UnregisterEventHotKey(ref)
            }
        }
        hotkeys.removeAll()
        if Self.hotkeyTraceEnabled {
            print("HotkeyManager: Unregistered all hotkeys")
        }
    }

    // MARK: - Event Handling

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handler: EventHandlerUPP = { (_, event, _) -> OSStatus in
            var hotkeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotkeyID
            )

            guard status == noErr else { return status }

            // Find and execute the matching action
            Task { @MainActor in
                if let manager = HotkeyManager.shared {
                    if let match = manager.hotkeys.first(where: { $0.id.id == hotkeyID.id }) {
                        match.action()
                    }
                }
            }

            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            nil,
            nil
        )
    }

    // MARK: - Helpers

    /// Check if accessibility permissions are granted
    static func checkAccessibilityPermissions() -> Bool {
        AXIsProcessTrusted()
    }

    /// Request accessibility permissions (shows system dialog)
    static func requestAccessibilityPermissions() {
        let options = [Self.axTrustedCheckOptionPromptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Get all registered hotkey descriptions
    func getRegisteredHotkeys() -> [(shortcut: String, description: String)] {
        Hotkey.allCases.map { ($0.displayString, $0.description) }
    }
}

// MARK: - Convenience Setup

extension HotkeyManager {
    /// Setup hotkeys with provided actions
    func setup(
        onGeneratePrompt: @escaping HotkeyAction,
        onForceCapture: @escaping HotkeyAction,
        onDecisionJournal: @escaping HotkeyAction,
        onGenerateTTS: @escaping HotkeyAction,
        onGenerateBrief: @escaping HotkeyAction,
        onSearchHistory: @escaping HotkeyAction
    ) {
        self.onGeneratePrompt = onGeneratePrompt
        self.onForceCapture = onForceCapture
        self.onDecisionJournal = onDecisionJournal
        self.onGenerateTTS = onGenerateTTS
        self.onGenerateBrief = onGenerateBrief
        self.onSearchHistory = onSearchHistory

        registerAllHotkeys()
    }
}
