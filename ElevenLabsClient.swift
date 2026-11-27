import Foundation

public final class ElevenLabsClient {
    public static let shared = ElevenLabsClient()
    
    private let defaultEndpoint = "https://api.elevenlabs.io/v1/speech-to-text"
    
    public init() {}
    
    /// 获取当前可用的 API Key（未配置时返回空字符串，需用户自行在偏好设置中填写）
    public func getApiKey() -> String {
        // 1. 先读取 UserDefaults 用户自定义设置
        if let saved = UserDefaults.standard.string(forKey: "ElevenLabs_API_KEY") {
            let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        
        // 2. 从环境变量读取
        if let env = ProcessInfo.processInfo.environment["ELEVENLABS_API_KEY"] {
            let trimmed = env.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        
        // 未配置则返回空，由用户在偏好设置中填写自己的 API Key
        return ""
    }
    
    /// 从可能含有富文本/格式的文本中提取 sk_ 开头的 API Key
    public func extractApiKey(from text: String) -> String? {
        let pattern = "sk_[a-zA-Z0-9]{32,}"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let nsString = text as NSString
            let results = regex.matches(in: text, range: NSRange(location: 0, length: nsString.length))
            if let match = results.first {
                return nsString.substring(with: match.range)
            }
        }
        return nil
    }
    
    /// 转写音频文件
    /// - Parameters:
    ///   - audioFileURL: 本地音频文件路径
    ///   - modelId: 模型名称 (默认 scribe_v1)
    ///   - languageCode: 指定语言代码 (可选，默认自动识别)
    /// - Returns: 转写出的字符串
    public func transcribe(audioFileURL: URL, modelId: String = "scribe_v1", languageCode: String? = nil) async throws -> String {
        let apiKey = getApiKey()
        guard !apiKey.isEmpty else {
            throw NSError(domain: "ElevenLabsClient", code: 401, userInfo: [NSLocalizedDescriptionKey: "未检测到 ElevenLabs API Key，请点击菜单栏图标 → 偏好设置填写您的 API Key"])
        }
        
        guard FileManager.default.fileExists(atPath: audioFileURL.path) else {
            throw NSError(domain: "ElevenLabsClient", code: 404, userInfo: [NSLocalizedDescriptionKey: "录音音频文件不存在"])
        }
        
        let audioData = try Data(contentsOf: audioFileURL)
        guard !audioData.isEmpty else {
            throw NSError(domain: "ElevenLabsClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "录音文件为空，录音时间可能太短"])
        }
        
        guard let url = URL(string: defaultEndpoint) else {
            throw NSError(domain: "ElevenLabsClient", code: 400, userInfo: [NSLocalizedDescriptionKey: "API 地址不正确"])
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        
        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        
        var body = Data()
        let filename = audioFileURL.lastPathComponent
        let mimeType = audioFileURL.pathExtension.lowercased() == "wav" ? "audio/wav" : "audio/m4a"
        
        // 1. file 字段
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)
        
        // 2. model_id 字段
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"model_id\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(modelId)\r\n".data(using: .utf8)!)
        
        // 3. tag_audio_events 字段 (明确设为 false，禁止模型标注提示音、音乐等环境音效)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"tag_audio_events\"\r\n\r\n".data(using: .utf8)!)
        body.append("false\r\n".data(using: .utf8)!)
        
        // 4. language_code 字段 (如果提供)
        if let lang = languageCode, !lang.isEmpty {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"language_code\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(lang)\r\n".data(using: .utf8)!)
        }
        
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "ElevenLabsClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "无效的网络响应"])
        }
        
        if httpResponse.statusCode >= 400 {
            let errorText = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "ElevenLabsClient", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "ElevenLabs API 报错 [\(httpResponse.statusCode)]: \(errorText)"])
        }
        
        struct TranscriptionResponse: Codable {
            let text: String?
            let language_code: String?
        }
        
        let decoder = JSONDecoder()
        let result = try decoder.decode(TranscriptionResponse.self, from: data)
        
        guard let text = result.text else {
            throw NSError(domain: "ElevenLabsClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "API 未返回识别文本"])
        }
        
        return Self.cleanTranscript(text)
    }
    
    /// 过滤清理首尾及文中可能出现的非语音/环境标注词（如“提示音”、“音乐声音”、[音乐]、(提示音) 等）
    public static func cleanTranscript(_ rawText: String) -> String {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        
        // 1. 移除常见的括号型非语音音频标注: [音乐], (提示音), （笑声）, [music], (applause) 等
        let bracketPattern = "(\\[[^\\]]*\\]|\\([^\\)]*\\)|（[^）]*）|【[^】]*】)"
        if let regex = try? NSRegularExpression(pattern: bracketPattern, options: []) {
            let keywords = ["音", "乐", "声", "歌", "铃", "笑", "掌", "咳", "叹", "music", "chime", "sound", "applause", "laughter", "cough", "sigh", "noise", "bell", "tone", "audio", "prompt"]
            
            let nsString = text as NSString
            let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsString.length)).reversed()
            
            for m in matches {
                let matchedStr = nsString.substring(with: m.range).lowercased()
                let containsKeyword = keywords.contains { matchedStr.contains($0) }
                if containsKeyword {
                    let range = Range(m.range, in: text)!
                    text.removeSubrange(range)
                }
            }
        }
        
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // 2. 循环剥离首尾未加括号的噪音词（如“提示音”、“音乐声音”）
        let noiseKeywords = [
            "提示音", "音乐声音", "音乐声", "背景音乐", "背景音", "轻快音乐", "轻松音乐",
            "轻音乐", "片头音乐", "片尾音乐", "伴奏声", "伴奏", "铃声", "音效", "嘟嘟声",
            "叮咚声", "叮咚", "水滴声", "按键音", "音乐",
            "prompt tone", "chime", "sound effect", "background music", "music"
        ]
        
        var changed = true
        while changed && !text.isEmpty {
            changed = false
            // 头部噪音过滤
            for kw in noiseKeywords {
                let prefixPattern = "^([，。！？、,.!?；;：:\"'“”‘’\\s]*\(NSRegularExpression.escapedPattern(for: kw))[，。！？、,.!?；;：:\"'“”‘’\\s]*)"
                if let regex = try? NSRegularExpression(pattern: prefixPattern, options: [.caseInsensitive]),
                   let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)),
                   match.range.location == 0 {
                    let range = Range(match.range, in: text)!
                    text.removeSubrange(range)
                    changed = true
                    break
                }
            }
            if changed { continue }
            
            // 尾部噪音过滤
            for kw in noiseKeywords {
                let suffixPattern = "([，。！？、,.!?；;：:\"'“”‘’\\s]*\(NSRegularExpression.escapedPattern(for: kw))[，。！？、,.!?；;：:\"'“”‘’\\s]*)$"
                if let regex = try? NSRegularExpression(pattern: suffixPattern, options: [.caseInsensitive]),
                   let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) {
                    let range = Range(match.range, in: text)!
                    text.removeSubrange(range)
                    changed = true
                    break
                }
            }
        }
        
        // 3. 去除首部残余标点
        let leadingPunctuation = CharacterSet(charactersIn: "，。！？、,.!?;:；：\"'“”‘’ \t\n\r")
        while let first = text.unicodeScalars.first, leadingPunctuation.contains(first) {
            text.removeFirst()
        }
        
        // 4. 去除尾部悬空逗号顿号
        let trailingPunctuation = CharacterSet(charactersIn: "，、,;； \t\n\r")
        while let last = text.unicodeScalars.last, trailingPunctuation.contains(last) {
            text.removeLast()
        }
        
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
