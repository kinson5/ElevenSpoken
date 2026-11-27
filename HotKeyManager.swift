import Foundation
import Carbon
import AppKit

public enum InputTriggerSource {
    case normal           // 右侧 Command 键：原样识别输入
    case translateEnglish // 右侧 Option 键：自动翻译为英文输入
}

public enum HotKeyPreset: String, CaseIterable, Identifiable {
    case dualRightKeys = "右侧 Command 原文 / 右侧 Option 英译 (推荐)"
    case rightCommandOnly = "仅右侧 Command 键"
    case optionSpace = "Option + Space (⌥ 空格)"
    case controlSpace = "Control + Space (⌃ 空格)"
    case cmdShiftSpace = "Cmd + Shift + Space (⌘⇧ 空格)"
    case f8 = "F8 键"
    
    public var id: String { self.rawValue }
    
    public var shortHint: String {
        switch self {
        case .dualRightKeys:
            return "右⌘ 正常 / 右⌥ 英译"
        case .rightCommandOnly:
            return "右⌘ 停止"
        case .optionSpace:
            return "⌥Space 停止"
        case .controlSpace:
            return "⌃Space 停止"
        case .cmdShiftSpace:
            return "⌘⇧Space 停止"
        case .f8:
            return "F8 停止"
        }
    }
    
    var keyCode: UInt32 {
        switch self {
        case .dualRightKeys, .rightCommandOnly:
            return 54 // kVK_RightCommand
        case .optionSpace, .controlSpace, .cmdShiftSpace:
            return UInt32(kVK_Space) // 49
        case .f8:
            return UInt32(kVK_F8) // 100
        }
    }
    
    var modifiers: UInt32 {
        switch self {
        case .dualRightKeys, .rightCommandOnly:
            return 0
        case .optionSpace:
            return UInt32(optionKey)
        case .controlSpace:
            return UInt32(controlKey)
        case .cmdShiftSpace:
            return UInt32(cmdKey | shiftKey)
        case .f8:
            return 0
        }
    }
}

public final class HotKeyManager {
    public static let shared = HotKeyManager()
    
    // Carbon 热键引用
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    
    // NSEvent 全局与本地修饰键监听器
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    
    // 回调事件
    public var onTrigger: ((InputTriggerSource) -> Void)?
    public var onHoldStart: ((InputTriggerSource) -> Void)?
    public var onHoldRelease: ((InputTriggerSource, Double) -> Void)?
    
    // 状态记录
    private var isRightCommandDown = false
    private var isRightOptionDown = false
    private var commandPressStartTime: Date?
    private var optionPressStartTime: Date?
    private var lastCommandPressTime = Date.distantPast
    private var lastOptionPressTime = Date.distantPast
    
    public private(set) var currentPreset: HotKeyPreset = .dualRightKeys
    
    private init() {
        setupCarbonEventHandler()
    }
    
    private func setupCarbonEventHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        
        let handler: EventHandlerUPP = { (_, _, _) -> OSStatus in
            DispatchQueue.main.async {
                HotKeyManager.shared.onTrigger?(.normal)
            }
            return noErr
        }
        
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, nil, &eventHandlerRef)
    }
    
    public func register(preset: HotKeyPreset) {
        self.currentPreset = preset
        unregisterCarbon()
        stopModifierMonitors()
        
        if preset == .dualRightKeys || preset == .rightCommandOnly {
            startModifierMonitors()
        } else {
            registerCarbon(preset: preset)
        }
    }
    
    public func registerDefault() {
        register(preset: .dualRightKeys)
    }
    
    // MARK: - Carbon 传统热键注册
    private func registerCarbon(preset: HotKeyPreset) {
        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = OSType(0x4556484B) // 'EVHK'
        hotKeyID.id = 1
        
        let status = RegisterEventHotKey(
            preset.keyCode,
            preset.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        
        if status != noErr {
            NSLog("ElevenSpoken: Failed to register Carbon hotkey with status \(status)")
        }
    }
    
    private func unregisterCarbon() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
    
    // MARK: - 双右侧键监听 (Right Command 54 & Right Option 61)
    private func startModifierMonitors() {
        stopModifierMonitors()
        
        let handleFlags: (NSEvent) -> Void = { [weak self] event in
            guard let self = self else { return }
            
            let now = Date()
            
            // 1. 右侧 Command 键 (keyCode 54) -> 原文输入
            if event.keyCode == 54 {
                let isCmdDown = event.modifierFlags.contains(.command)
                
                if isCmdDown && !self.isRightCommandDown {
                    // 按键防抖：200ms 内不重复响应按压动作
                    guard now.timeIntervalSince(self.lastCommandPressTime) > 0.20 else { return }
                    self.isRightCommandDown = true
                    self.lastCommandPressTime = now
                    self.commandPressStartTime = now
                    DispatchQueue.main.async {
                        self.onHoldStart?(.normal)
                    }
                } else if !isCmdDown && self.isRightCommandDown {
                    self.isRightCommandDown = false
                    let duration = self.commandPressStartTime.map { now.timeIntervalSince($0) } ?? 0
                    self.commandPressStartTime = nil
                    DispatchQueue.main.async {
                        self.onHoldRelease?(.normal, duration)
                    }
                }
            }
            
            // 2. 右侧 Option 键 (keyCode 61) -> 英译输入 (仅在 dualRightKeys 模式下生效)
            if self.currentPreset == .dualRightKeys && event.keyCode == 61 {
                let isOptDown = event.modifierFlags.contains(.option)
                
                if isOptDown && !self.isRightOptionDown {
                    // 按键防抖：200ms 内不重复响应按压动作
                    guard now.timeIntervalSince(self.lastOptionPressTime) > 0.20 else { return }
                    self.isRightOptionDown = true
                    self.lastOptionPressTime = now
                    self.optionPressStartTime = now
                    DispatchQueue.main.async {
                        self.onHoldStart?(.translateEnglish)
                    }
                } else if !isOptDown && self.isRightOptionDown {
                    self.isRightOptionDown = false
                    let duration = self.optionPressStartTime.map { now.timeIntervalSince($0) } ?? 0
                    self.optionPressStartTime = nil
                    DispatchQueue.main.async {
                        self.onHoldRelease?(.translateEnglish, duration)
                    }
                }
            }
        }
        
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handleFlags)
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handleFlags(event)
            return event
        }
    }
    
    private func stopModifierMonitors() {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m); globalFlagsMonitor = nil }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m); localFlagsMonitor = nil }
        isRightCommandDown = false
        isRightOptionDown = false
        commandPressStartTime = nil
        optionPressStartTime = nil
    }
    
    deinit {
        unregisterCarbon()
        stopModifierMonitors()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}
