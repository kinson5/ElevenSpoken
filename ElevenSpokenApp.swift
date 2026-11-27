import SwiftUI
import AppKit
import Combine
import AVFoundation

@main
struct ElevenSpokenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject, @unchecked Sendable {
    var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()
    private var settingsWindowController: NSWindowController?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 隐藏 Dock 图标，纯菜单栏 Agent
        NSApp.setActivationPolicy(.accessory)
        
        setupStatusItem()
        setupHotKey()
        setupAudioObservers()
        
        // 预初始化 HUD 浮窗
        FloatingHUDController.shared.setup()
        
        // 首次启动时，若 UserDefaults 中没有 API Key 且环境变量提供了 ELEVENLABS_API_KEY，则载入并保存
        let currentKey = ElevenLabsClient.shared.getApiKey()
        if !currentKey.isEmpty && UserDefaults.standard.string(forKey: "ElevenLabs_API_KEY") == nil {
            UserDefaults.standard.set(currentKey, forKey: "ElevenLabs_API_KEY")
        }
        
        // 默认自动粘贴开启
        if UserDefaults.standard.object(forKey: "ElevenSpoken_AutoPaste") == nil {
            UserDefaults.standard.set(true, forKey: "ElevenSpoken_AutoPaste")
        }
        
        // 默认声音开启
        if UserDefaults.standard.object(forKey: "ElevenSpoken_SoundEnabled") == nil {
            UserDefaults.standard.set(true, forKey: "ElevenSpoken_SoundEnabled")
        }
        
        // 默认快捷键设为双右侧键 (右⌘ 原文 / 右⌥ 英译)
        if UserDefaults.standard.string(forKey: "ElevenSpoken_HotKeyPreset") == nil ||
           UserDefaults.standard.string(forKey: "ElevenSpoken_HotKeyPreset") == "Option + Space (⌥ 空格)" ||
           UserDefaults.standard.string(forKey: "ElevenSpoken_HotKeyPreset") == "仅右侧 Command 键" {
            UserDefaults.standard.set(HotKeyPreset.dualRightKeys.rawValue, forKey: "ElevenSpoken_HotKeyPreset")
        }
        
        NSLog("ElevenSpoken launched successfully!")
    }
    
    // MARK: - 状态栏菜单
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusItemIcon(isRecording: false)
        refreshMenu()
    }
    
    func updateStatusItemIcon(isRecording: Bool) {
        guard let button = statusItem?.button else { return }
        if isRecording {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            let img = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "正在录音")?.withSymbolConfiguration(config)
            img?.isTemplate = false
            button.image = img
            button.contentTintColor = .systemRed
        } else {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            let img = NSImage(systemSymbolName: "waveform", accessibilityDescription: "ElevenSpoken")?.withSymbolConfiguration(config)
            img?.isTemplate = true
            button.image = img
            button.contentTintColor = nil
        }
    }
    
    func refreshMenu() {
        let menu = NSMenu()
        
        let isRecording = AudioRecorder.shared.isRecording
        let recordTitle = isRecording ? "⏹️ 停止录音并转写" : "🎙️ 开始语音输入"
        let recordItem = NSMenuItem(title: recordTitle, action: #selector(toggleRecordingFromMenu), keyEquivalent: "")
        recordItem.target = self
        menu.addItem(recordItem)
        
        let hotKeyName = UserDefaults.standard.string(forKey: "ElevenSpoken_HotKeyPreset") ?? HotKeyPreset.dualRightKeys.rawValue
        let hotKeyHint = NSMenuItem(title: "快捷键: \(hotKeyName)", action: nil, keyEquivalent: "")
        hotKeyHint.isEnabled = false
        menu.addItem(hotKeyHint)
        
        menu.addItem(NSMenuItem.separator())
        
        // 最近历史记录
        let historyMenu = NSMenu()
        let recentItems = HistoryStore.shared.items.prefix(6)
        if recentItems.isEmpty {
            let emptyItem = NSMenuItem(title: "暂无记录", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            historyMenu.addItem(emptyItem)
        } else {
            for item in recentItems {
                let textSnippet = item.text.count > 28 ? String(item.text.prefix(28)) + "..." : item.text
                let histItem = NSMenuItem(title: textSnippet, action: #selector(copyHistoryItem(_:)), keyEquivalent: "")
                histItem.representedObject = item.text
                histItem.target = self
                historyMenu.addItem(histItem)
            }
            historyMenu.addItem(NSMenuItem.separator())
            let clearItem = NSMenuItem(title: "清空历史记录", action: #selector(clearHistory), keyEquivalent: "")
            clearItem.target = self
            historyMenu.addItem(clearItem)
        }
        
        let historyMenuItem = NSMenuItem(title: "📜 最近输入历史", action: nil, keyEquivalent: "")
        historyMenuItem.submenu = historyMenu
        menu.addItem(historyMenuItem)
        
        // 偏好设置
        let settingsItem = NSMenuItem(title: "⚙️ 偏好设置...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // 退出
        let quitItem = NSMenuItem(title: "退出 ElevenSpoken", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        statusItem?.menu = menu
    }
    
    // MARK: - 全局快捷键与输入模式
    private var recordingStartedViaHold = false
    private var targetApp: NSRunningApplication?
    private var currentMode: InputTriggerSource = .normal
    private var isStartingRecording = false

    private func setupHotKey() {
        let presetRaw = UserDefaults.standard.string(forKey: "ElevenSpoken_HotKeyPreset") ?? HotKeyPreset.dualRightKeys.rawValue
        let preset = HotKeyPreset(rawValue: presetRaw) ?? .dualRightKeys
        
        FloatingHUDController.shared.hotKeyHint = preset.shortHint
        
        HotKeyManager.shared.onTrigger = { [weak self] mode in
            self?.toggleRecording(mode: mode)
        }
        
        HotKeyManager.shared.onHoldStart = { [weak self] mode in
            guard let self = self else { return }
            if AudioRecorder.shared.isRecording {
                // 如果已在录音中，再次按下代表停止并转写
                self.recordingStartedViaHold = false
                self.stopAndTranscribe()
            } else {
                // 开始录音
                self.recordingStartedViaHold = true
                self.currentMode = mode
                self.startRecording(mode: mode)
            }
        }
        
        HotKeyManager.shared.onHoldRelease = { [weak self] mode, duration in
            guard let self = self else { return }
            if AudioRecorder.shared.isRecording && self.recordingStartedViaHold {
                if duration >= 0.45 {
                    // 长按说话模式：松开即结束并转写
                    self.recordingStartedViaHold = false
                    self.stopAndTranscribe()
                } else {
                    // 单按点击模式：保持录音状态，等待用户下次点击结束
                    self.recordingStartedViaHold = false
                }
            }
        }
        
        HotKeyManager.shared.register(preset: preset)
    }
    
    private func cancelCurrentRecording() {
        if AudioRecorder.shared.isRecording {
            AudioRecorder.shared.cancelRecording()
            FloatingHUDController.shared.hide()
            updateStatusItemIcon(isRecording: false)
            refreshMenu()
        }
    }
    
    // MARK: - 录音与转写联动
    private func setupAudioObservers() {
        AudioRecorder.shared.$audioLevel
            .receive(on: DispatchQueue.main)
            .sink { level in
                FloatingHUDController.shared.audioLevel = level
            }
            .store(in: &cancellables)
            
        AudioRecorder.shared.$recordingDuration
            .receive(on: DispatchQueue.main)
            .sink { duration in
                let minutes = Int(duration) / 60
                let seconds = Int(duration) % 60
                FloatingHUDController.shared.durationText = String(format: "%02d:%02d", minutes, seconds)
            }
            .store(in: &cancellables)
    }
    
    @objc func toggleRecordingFromMenu() {
        toggleRecording(mode: .normal)
    }
    
    func toggleRecording(mode: InputTriggerSource) {
        if AudioRecorder.shared.isRecording {
            stopAndTranscribe()
        } else {
            self.currentMode = mode
            startRecording(mode: mode)
        }
    }
    
    private func startRecording(mode: InputTriggerSource = .normal) {
        if AudioRecorder.shared.isRecording || isStartingRecording {
            return
        }
        isStartingRecording = true
        defer { isStartingRecording = false }
        
        self.currentMode = mode
        
        // API Key 检查：留空时引导用户填写自己的 ElevenLabs API Key
        if ElevenLabsClient.shared.getApiKey().isEmpty {
            FloatingHUDController.shared.showError(message: "请先在「偏好设置」中填写您的 ElevenLabs API Key")
            openSettings()
            return
        }
        
        // 权限检查
        let status = AudioRecorder.shared.checkPermission()
        if status == .denied || status == .restricted {
            FloatingHUDController.shared.showError(message: "麦克风权限被拒绝，请在系统设置中允许")
            return
        }
        
        if status == .notDetermined {
            AudioRecorder.shared.requestPermission { [weak self] granted in
                if granted {
                    self?.startRecording(mode: mode)
                } else {
                    FloatingHUDController.shared.showError(message: "麦克风未授权")
                }
            }
            return
        }
        
        do {
            targetApp = NSWorkspace.shared.frontmostApplication
            try AudioRecorder.shared.startRecording()
            TextInjector.shared.playStartSound()
            updateStatusItemIcon(isRecording: true)
            
            if mode == .translateEnglish {
                FloatingHUDController.shared.showRecording(title: "正在倾听 (翻译为英文)...", hint: "右⌥ 停止")
            } else {
                FloatingHUDController.shared.showRecording(title: "正在倾听 (原文输入)...", hint: "右⌘ 停止")
            }
            refreshMenu()
        } catch {
            FloatingHUDController.shared.showError(message: "启动录音失败: \(error.localizedDescription)")
        }
    }
    
    private func stopAndTranscribe() {
        let duration = AudioRecorder.shared.recordingDuration
        guard let audioURL = AudioRecorder.shared.stopRecording() else {
            FloatingHUDController.shared.hide()
            updateStatusItemIcon(isRecording: false)
            refreshMenu()
            return
        }
        
        updateStatusItemIcon(isRecording: false)
        refreshMenu()
        
        // 录音太短（小于 0.4 秒可能是误触）
        if duration < 0.4 {
            FloatingHUDController.shared.hide()
            try? FileManager.default.removeItem(at: audioURL)
            return
        }
        
        let mode = self.currentMode
        if mode == .translateEnglish {
            FloatingHUDController.shared.showTranscribing(title: "ElevenLabs 识别并翻译为英文中...")
        } else {
            FloatingHUDController.shared.showTranscribing(title: "ElevenLabs Scribe 识别中...")
        }
        
        Task {
            do {
                let model = UserDefaults.standard.string(forKey: "ElevenSpoken_Model") ?? "scribe_v1"
                let rawText = try await ElevenLabsClient.shared.transcribe(audioFileURL: audioURL, modelId: model)
                
                var finalText = rawText
                var successNote = "已自动输入"
                
                if mode == .translateEnglish {
                    do {
                        let translated = try await Translator.shared.translateToEnglish(text: rawText)
                        if !translated.isEmpty {
                            finalText = ElevenLabsClient.cleanTranscript(translated)
                            successNote = "已英译并自动输入"
                        }
                    } catch {
                        NSLog("Translation error: \(error.localizedDescription)")
                    }
                }
                
                let outputText = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
                if outputText.isEmpty {
                    await MainActor.run {
                        FloatingHUDController.shared.hide()
                    }
                    try? FileManager.default.removeItem(at: audioURL)
                    return
                }
                let originalText = rawText
                let outputNote = successNote
                let isTranslateMode = (mode == .translateEnglish)
                
                await MainActor.run { [weak self] in
                    // 保存历史记录
                    let historyRecord = isTranslateMode ? "[英译] \(outputText)  (原文: \(originalText))" : outputText
                    HistoryStore.shared.add(text: historyRecord, duration: duration)
                    
                    let autoPaste = UserDefaults.standard.bool(forKey: "ElevenSpoken_AutoPaste")
                    let result = TextInjector.shared.inject(text: outputText, autoPaste: autoPaste, targetApp: self?.targetApp)
                    
                    TextInjector.shared.playSuccessSound()
                    
                    let note: String
                    switch result {
                    case .pasted:
                        note = outputNote
                    case .copiedOnly(let reason):
                        note = reason
                    }
                    
                    FloatingHUDController.shared.showSuccess(text: outputText, note: note)
                    self?.refreshMenu()
                }
            } catch {
                await MainActor.run {
                    TextInjector.shared.playErrorSound()
                    FloatingHUDController.shared.showError(message: error.localizedDescription)
                }
            }
            
            // 清理录音文件
            try? FileManager.default.removeItem(at: audioURL)
        }
    }
    
    @objc func copyHistoryItem(_ sender: NSMenuItem) {
        if let text = sender.representedObject as? String {
            _ = TextInjector.shared.inject(text: text, autoPaste: false)
        }
    }
    
    @objc func clearHistory() {
        HistoryStore.shared.clear()
        refreshMenu()
    }
    
    @objc func openSettings() {
        if settingsWindowController == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 440),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "ElevenSpoken 偏好设置"
            window.center()
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView())
            settingsWindowController = NSWindowController(window: window)
        }
        
        settingsWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    @objc func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - 偏好设置 ViewModel
@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var apiKey: String = "" {
        didSet { UserDefaults.standard.set(apiKey, forKey: "ElevenLabs_API_KEY") }
    }
    @Published var hotKeyPreset: String = HotKeyPreset.dualRightKeys.rawValue {
        didSet {
            UserDefaults.standard.set(hotKeyPreset, forKey: "ElevenSpoken_HotKeyPreset")
            if let p = HotKeyPreset(rawValue: hotKeyPreset) {
                HotKeyManager.shared.register(preset: p)
                FloatingHUDController.shared.hotKeyHint = p.shortHint
            }
        }
    }
    @Published var modelId: String = "scribe_v1" {
        didSet { UserDefaults.standard.set(modelId, forKey: "ElevenSpoken_Model") }
    }
    @Published var autoPaste: Bool = true {
        didSet { UserDefaults.standard.set(autoPaste, forKey: "ElevenSpoken_AutoPaste") }
    }
    @Published var soundEnabled: Bool = true {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: "ElevenSpoken_SoundEnabled") }
    }
    
    @Published var isAccessibilityGranted: Bool = false
    @Published var micStatusText: String = ""
    @Published var isTestingAPI: Bool = false
    @Published var testResultText: String = ""
    
    init() {
        self.apiKey = ElevenLabsClient.shared.getApiKey()
        self.hotKeyPreset = UserDefaults.standard.string(forKey: "ElevenSpoken_HotKeyPreset") ?? HotKeyPreset.dualRightKeys.rawValue
        self.modelId = UserDefaults.standard.string(forKey: "ElevenSpoken_Model") ?? "scribe_v1"
        self.autoPaste = UserDefaults.standard.object(forKey: "ElevenSpoken_AutoPaste") as? Bool ?? true
        self.soundEnabled = UserDefaults.standard.object(forKey: "ElevenSpoken_SoundEnabled") as? Bool ?? true
        checkPermissions()
    }
    
    func checkPermissions() {
        let mic = AudioRecorder.shared.checkPermission()
        switch mic {
        case .authorized:
            micStatusText = "已允许"
        case .denied, .restricted:
            micStatusText = "已拒绝 (需在系统设置中开启)"
        case .notDetermined:
            micStatusText = "首次启动时提示"
        @unknown default:
            micStatusText = "未知"
        }
        
        isAccessibilityGranted = TextInjector.shared.isAccessibilityGranted()
    }
    
    func testConnection() {
        isTestingAPI = true
        testResultText = "测试中..."
        
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            guard let url = URL(string: "https://api.elevenlabs.io/v1/user") else { return }
            var req = URLRequest(url: url)
            req.setValue(trimmedKey, forHTTPHeaderField: "xi-api-key")
            
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                await MainActor.run {
                    self.isTestingAPI = false
                    if let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                        self.testResultText = "✅ API Key 连接成功!"
                    } else {
                        self.testResultText = "❌ 验证失败，请检查 Key"
                    }
                }
            } catch {
                await MainActor.run {
                    self.isTestingAPI = false
                    self.testResultText = "❌ 网络错误: \(error.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - 偏好设置视图
struct SettingsView: View {
    @StateObject private var vm = SettingsViewModel()
    
    var body: some View {
        Form {
            Section(header: Text("ElevenLabs API 配置").font(.headline)) {
                VStack(alignment: .leading, spacing: 6) {
                    SecureField("请填写您的 ElevenLabs API Key (sk_...)", text: $vm.apiKey)
                        .textFieldStyle(.roundedBorder)
                    
                    HStack {
                        Button("测试 API 连接") {
                            vm.testConnection()
                        }
                        .disabled(vm.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isTestingAPI)
                        
                        if let apiKeyURL = URL(string: "https://elevenlabs.io/app/settings/api-keys") {
                            Link("获取 API Key ↗", destination: apiKeyURL)
                                .font(.caption)
                        }
                        
                        if vm.isTestingAPI {
                            ProgressView()
                                .scaleEffect(0.7)
                        }
                        
                        Text(vm.testResultText)
                            .font(.caption)
                            .foregroundColor(vm.testResultText.contains("成功") ? .green : .orange)
                    }
                }
                
                Picker("转写模型:", selection: $vm.modelId) {
                    Text("scribe_v1 (多语言支持，推荐)").tag("scribe_v1")
                    Text("scribe_v1_base (基础版)").tag("scribe_v1_base")
                }
            }
            .padding(.bottom, 8)
            
            Section(header: Text("交互与控制").font(.headline)) {
                Picker("全局唤醒快捷键:", selection: $vm.hotKeyPreset) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset.rawValue)
                    }
                }
                
                Toggle("转写完成后自动键入光标处 (模拟 Cmd+V)", isOn: $vm.autoPaste)
                Toggle("启用开始/完成操作提示音", isOn: $vm.soundEnabled)
            }
            .padding(.bottom, 8)
            
            Section(header: Text("系统权限状态").font(.headline)) {
                HStack {
                    Image(systemName: "mic.fill")
                        .foregroundColor(.blue)
                    Text("麦克风权限:")
                    Spacer()
                    Text(vm.micStatusText)
                        .foregroundColor(vm.micStatusText.contains("已允许") ? .green : .orange)
                    Button("检查") {
                        vm.checkPermissions()
                    }
                }
                
                HStack {
                    Image(systemName: "keyboard.fill")
                        .foregroundColor(.purple)
                    Text("辅助功能权限 (自动输入所必需):")
                    Spacer()
                    Text(vm.isAccessibilityGranted ? "已允许" : "未开启")
                        .foregroundColor(vm.isAccessibilityGranted ? .green : .orange)
                    Button("授权设置") {
                        TextInjector.shared.promptAccessibilityPermission()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            vm.checkPermissions()
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 480, height: 420)
    }
}
