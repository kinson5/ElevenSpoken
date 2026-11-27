import SwiftUI
import AppKit

public enum HUDState: Equatable {
    case hidden
    case recording
    case transcribing
    case success(text: String, note: String)
    case error(message: String)
}

final class NonKeyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override var acceptsFirstResponder: Bool { false }
}

public final class FloatingHUDController: ObservableObject {
    public static let shared = FloatingHUDController()
    
    @Published public var state: HUDState = .hidden
    @Published public var audioLevel: Float = 0.0
    @Published public var durationText: String = "00:00"
    @Published public var hotKeyHint: String = "右⌘ 停止"
    @Published public var recordingTitle: String = "正在倾听..."
    @Published public var transcribingTitle: String = "ElevenLabs Scribe 识别中..."
    
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    
    init() {}
    
    public func setup() {
        if panel != nil { return }
        
        let contentView = HUDView(controller: self)
        let hostingView = NSHostingView(rootView: contentView)
        
        let p = NonKeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 64),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .floating
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.contentView = hostingView
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        self.panel = p
    }
    
    public func showRecording(title: String = "正在倾听...", hint: String = "右⌘ 停止") {
        setup()
        dismissWorkItem?.cancel()
        state = .recording
        recordingTitle = title
        hotKeyHint = hint
        updatePosition()
        panel?.orderFrontRegardless()
    }
    
    public func showTranscribing(title: String = "ElevenLabs Scribe 识别中...") {
        setup()
        dismissWorkItem?.cancel()
        state = .transcribing
        transcribingTitle = title
        updatePosition()
        panel?.orderFrontRegardless()
    }
    
    public func showSuccess(text: String, note: String = "") {
        setup()
        dismissWorkItem?.cancel()
        state = .success(text: text, note: note)
        updatePosition()
        panel?.orderFrontRegardless()
        
        let item = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: item)
    }
    
    public func showError(message: String) {
        setup()
        dismissWorkItem?.cancel()
        state = .error(message: message)
        updatePosition()
        panel?.orderFrontRegardless()
        
        let item = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }
    
    public func hide() {
        dismissWorkItem?.cancel()
        state = .hidden
        panel?.orderOut(nil)
    }
    
    private func updatePosition() {
        guard let p = panel, let screen = NSScreen.main else { return }
        let screenRect = screen.visibleFrame
        let panelWidth: CGFloat = 360
        let panelHeight: CGFloat = 64
        
        let x = screenRect.origin.x + (screenRect.width - panelWidth) / 2
        // 显示在屏幕底部上方 100pt 处，优雅且不挡视野
        let y = screenRect.origin.y + 90
        
        p.setFrame(NSRect(x: x, y: y, width: panelWidth, height: panelHeight), display: true)
    }
}

struct HUDView: View {
    @ObservedObject var controller: FloatingHUDController
    
    var body: some View {
        HStack(spacing: 12) {
            switch controller.state {
            case .recording:
                recordingView
            case .transcribing:
                transcribingView
            case .success(let text, let note):
                successView(text: text, note: note)
            case .error(let message):
                errorView(message: message)
            case .hidden:
                EmptyView()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minWidth: 320, maxWidth: 360, minHeight: 52)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1)
            }
        )
        .shadow(color: Color.black.opacity(0.25), radius: 16, x: 0, y: 8)
        .animation(.easeInOut(duration: 0.2), value: controller.state)
    }
    
    private var recordingView: some View {
        HStack(spacing: 12) {
            // 脉冲红点
            Circle()
                .fill(Color.red)
                .frame(width: 12, height: 12)
                .overlay(
                    Circle()
                        .stroke(Color.red.opacity(0.4), lineWidth: 3)
                        .scaleEffect(1.0 + CGFloat(controller.audioLevel) * 0.8)
                )
            
            // 音波波动柱状图
            HStack(spacing: 3) {
                ForEach(0..<5) { index in
                    Capsule()
                        .fill(Color.primary.opacity(0.85))
                        .frame(width: 3.5, height: max(6, CGFloat(controller.audioLevel) * CGFloat(18 + index * 4)))
                        .animation(.spring(response: 0.15, dampingFraction: 0.5), value: controller.audioLevel)
                }
            }
            .frame(width: 32, height: 24)
            
            Text(controller.recordingTitle)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary)
            
            Spacer()
            
            Text(controller.durationText)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(.secondary)
            
            Text(controller.hotKeyHint)
                .font(.system(size: 11, weight: .regular))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.08))
                .cornerRadius(6)
                .foregroundColor(.secondary)
        }
    }
    
    private var transcribingView: some View {
        HStack(spacing: 12) {
            ProgressView()
                .scaleEffect(0.85)
            
            Text(controller.transcribingTitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary)
            
            Spacer()
        }
    }
    
    private func successView(text: String, note: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
                .font(.system(size: 16))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundColor(.primary)
                
                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
        }
    }
    
    private func errorView(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.system(size: 16))
            
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
                .foregroundColor(.primary)
            
            Spacer()
        }
    }
}
