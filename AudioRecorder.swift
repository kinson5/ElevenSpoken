import Foundation
import AVFoundation

public final class AudioRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    public static let shared = AudioRecorder()
    
    @Published public private(set) var isRecording = false
    @Published public private(set) var audioLevel: Float = 0.0
    @Published public private(set) var recordingDuration: TimeInterval = 0
    
    private var audioRecorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var startTime: Date?
    
    public private(set) var currentAudioURL: URL?
    
    override init() {
        super.init()
    }
    
    /// 检查麦克风权限状态
    public func checkPermission() -> AVAuthorizationStatus {
        return AVCaptureDevice.authorizationStatus(for: .audio)
    }
    
    /// 请求麦克风权限
    public func requestPermission(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }
    
    /// 开始录音
    public func startRecording() throws {
        if isRecording { return }
        
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent("ElevenSpoken_\(UUID().uuidString).m4a")
        self.currentAudioURL = fileURL
        
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            AVEncoderBitRateKey: 32000
        ]
        
        audioRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
        audioRecorder?.delegate = self
        audioRecorder?.isMeteringEnabled = true
        
        guard audioRecorder?.record() == true else {
            throw NSError(domain: "AudioRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法启动录音设备，请检查麦克风权限"])
        }
        
        isRecording = true
        startTime = Date()
        recordingDuration = 0
        
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self = self, let recorder = self.audioRecorder, recorder.isRecording else { return }
            recorder.updateMeters()
            let power = recorder.averagePower(forChannel: 0)
            // power 范围约为 -60dB 到 0dB，归一化到 0.0 ~ 1.0
            let linear = max(0.0, min(1.0, (power + 50.0) / 50.0))
            self.audioLevel = linear
            if let start = self.startTime {
                self.recordingDuration = Date().timeIntervalSince(start)
            }
        }
    }
    
    /// 停止录音并返回音频文件路径
    public func stopRecording() -> URL? {
        meterTimer?.invalidate()
        meterTimer = nil
        
        audioRecorder?.stop()
        audioRecorder = nil
        isRecording = false
        audioLevel = 0.0
        
        return currentAudioURL
    }
    
    /// 取消当前录音并删除临时文件
    public func cancelRecording() {
        meterTimer?.invalidate()
        meterTimer = nil
        
        audioRecorder?.stop()
        audioRecorder = nil
        isRecording = false
        audioLevel = 0.0
        
        if let url = currentAudioURL {
            try? FileManager.default.removeItem(at: url)
            currentAudioURL = nil
        }
    }
}
