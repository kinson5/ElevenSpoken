import Foundation
import AppKit
import ApplicationServices

public enum InjectionResult {
    case pasted
    case copiedOnly(reason: String)
}

public final class TextInjector {
    public static let shared = TextInjector()
    
    public init() {}
    
    /// 检查是否有辅助功能权限（用于模拟键盘 Cmd+V）
    public func isAccessibilityGranted() -> Bool {
        return AXIsProcessTrusted()
    }
    
    /// 请求系统辅助功能权限提示
    public func promptAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    
    /// 将文本写入剪贴板，并向当前激活的软件发送 Cmd+V
    public func inject(text: String, autoPaste: Bool = true, targetApp: NSRunningApplication? = nil) -> InjectionResult {
        guard !text.isEmpty else { return .copiedOnly(reason: "空文本") }
        
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        
        guard autoPaste else {
            return .copiedOnly(reason: "已复制到剪贴板")
        }
        
        let granted = isAccessibilityGranted()
        if !granted {
            // 未授权辅助功能时，主动触发系统提示弹窗引导用户去开启
            promptAccessibilityPermission()
        }
        
        // 1. 确保目标软件处于最前台激活状态
        if let app = targetApp, app.bundleIdentifier != Bundle.main.bundleIdentifier {
            app.activate()
        }
        
        // 2. 适当延迟 120ms，给窗口管理器和目标输入框充足时间聚焦并消化按键释放
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            self.simulatePaste()
        }
        
        if granted {
            return .pasted
        } else {
            return .copiedOnly(reason: "已复制（请在系统设置中允许辅助功能以开启自动打字）")
        }
    }
    
    private var lastPasteTime: Date = Date.distantPast

    /// 模拟按下 Command + V
    private func simulatePaste() {
        let now = Date()
        guard now.timeIntervalSince(lastPasteTime) > 0.3 else { return }
        lastPasteTime = now
        
        let src = CGEventSource(stateID: .combinedSessionState)
        let vKeyCode: CGKeyCode = 9 // Virtual key code for 'v'
        
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: vKeyCode, keyDown: true)
        keyDown?.flags = .maskCommand
        
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: vKeyCode, keyDown: false)
        keyUp?.flags = .maskCommand
        
        // 仅向当前用户会话发送一次精准的 Cmd+V 粘贴事件
        keyDown?.post(tap: .cgSessionEventTap)
        keyUp?.post(tap: .cgSessionEventTap)
    }
    
    private var lastStartSoundTime: Date = Date.distantPast
    private var customStartSound: NSSound? = {
        if let url = Bundle.main.url(forResource: "start_tone", withExtension: "wav") {
            return NSSound(contentsOf: url, byReference: true)
        }
        return nil
    }()
    
    public func playStartSound() {
        guard UserDefaults.standard.bool(forKey: "ElevenSpoken_SoundEnabled") != false else { return }
        let now = Date()
        guard now.timeIntervalSince(lastStartSoundTime) > 0.4 else { return }
        lastStartSoundTime = now
        
        // 优先使用简短温和的单次提示音 (100ms)，避免 Pop.aiff 水泡连续响好几声的问题
        if let sound = customStartSound ?? (Bundle.main.url(forResource: "start_tone", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }) {
            sound.stop()
            sound.play()
        } else if let bottle = NSSound(named: "Bottle") {
            bottle.stop()
            bottle.play()
        } else {
            NSSound(named: "Tink")?.play()
        }
    }
    
    public func playSuccessSound() {
        if UserDefaults.standard.bool(forKey: "ElevenSpoken_SoundEnabled") != false {
            NSSound(named: "Tink")?.play()
        }
    }
    
    public func playErrorSound() {
        if UserDefaults.standard.bool(forKey: "ElevenSpoken_SoundEnabled") != false {
            NSSound(named: "Basso")?.play()
        }
    }
}
