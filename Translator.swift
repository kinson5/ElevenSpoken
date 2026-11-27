import Foundation

public final class Translator {
    public static let shared = Translator()
    
    private init() {}
    
    /// 将文本自动翻译为英文（支持中文、各类方言与混合文本）
    public func translateToEnglish(text: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        
        // 1. 如果文本自身没有包含任何汉字（例如已经是纯英文、数字或标点），直接返回
        if trimmed.range(of: "\\p{Han}", options: .regularExpression) == nil {
            return trimmed
        }
        
        // 2. 方案 A（首选推荐）：硅基流动 Qwen2.5-7B AI 大模型（国内毫秒级直连，语境极度地道）
        if let aiResult = await translateViaSiliconFlow(text: trimmed), !aiResult.isEmpty {
            return aiResult
        }
        
        // 3. 方案 B（备用兜底）：MyMemory 全球免费多语言翻译接口（免 Key，国内直连稳定）
        if let fallbackResult = await translateViaMyMemory(text: trimmed), !fallbackResult.isEmpty {
            return fallbackResult
        }
        
        // 4. 极端网络异常兜底：返回原文
        return trimmed
    }
    
    private func getSiliconFlowKey() -> String {
        if let saved = UserDefaults.standard.string(forKey: "SiliconFlow_API_KEY") {
            let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }
    
    /// 硅基流动 AI 大模型翻译实现 (通义千问 Qwen2.5-7B)
    private func translateViaSiliconFlow(text: String) async -> String? {
        let apiKey = getSiliconFlowKey()
        guard !apiKey.isEmpty else { return nil }
        guard let url = URL(string: "https://api.siliconflow.cn/v1/chat/completions") else { return nil }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let payload: [String: Any] = [
            "model": "Qwen/Qwen2.5-7B-Instruct",
            "messages": [
                [
                    "role": "system",
                    "content": "You are a professional translator. Translate the user input into natural, fluent English. Output ONLY the translated English text. Do not add quotes, explanations, prefixes, or any other notes."
                ],
                [
                    "role": "user",
                    "content": text
                ]
            ],
            "temperature": 0.2
        ]
        
        guard let httpBody = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        request.httpBody = httpBody
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return nil
            }
            
            struct ChatCompletionResponse: Codable {
                struct Choice: Codable {
                    struct Message: Codable {
                        let content: String?
                    }
                    let message: Message?
                }
                let choices: [Choice]?
            }
            
            let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
            if let content = decoded.choices?.first?.message?.content?.trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty {
                var cleaned = content
                if cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"") && cleaned.count > 1 {
                    cleaned = String(cleaned.dropFirst().dropLast())
                }
                return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } catch {
            return nil
        }
        
        return nil
    }
    
    /// MyMemory 公共翻译接口备用方案
    private func translateViaMyMemory(text: String) async -> String? {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.mymemory.translated.net/get?q=\(encoded)&langpair=zh-CN|en") else {
            return nil
        }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return nil
            }
            
            struct MyMemoryResponse: Codable {
                struct ResponseData: Codable {
                    let translatedText: String?
                }
                let responseData: ResponseData?
            }
            
            let decoded = try JSONDecoder().decode(MyMemoryResponse.self, from: data)
            if let result = decoded.responseData?.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines), !result.isEmpty {
                return result
            }
        } catch {
            return nil
        }
        
        return nil
    }
}
