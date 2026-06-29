import Foundation

/// LLM 调用客户端 —— OpenAI Chat Completions 协议
/// DeepSeek / 智谱 / Kimi / 阿里 / 硅基流动 / OpenAI 都用同一份代码
final class LLMService {
    static let shared = LLMService()

    /// 错误类型
    enum LLMError: LocalizedError {
        case notConfigured
        case invalidURL
        case http(Int, String)
        case decodeFailed(String)
        case emptyResponse

        var errorDescription: String? {
            switch self {
            case .notConfigured:       return "AI 配置不完整,请在偏好设置中填写 Base URL / API Key / Model"
            case .invalidURL:          return "Base URL 不合法"
            case .http(let code, let msg): return "HTTP \(code): \(msg)"
            case .decodeFailed(let s): return "响应解析失败:\(s)"
            case .emptyResponse:       return "AI 返回为空"
            }
        }
    }

    // MARK: - 请求 / 响应模型

    private struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    private struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let temperature: Double?
        let stream: Bool
    }

    private struct ChatResponse: Codable {
        struct Choice: Codable {
            struct Msg: Codable { let content: String? }
            let message: Msg
        }
        let choices: [Choice]
    }

    private struct APIError: Codable {
        struct E: Codable { let message: String?; let type: String?; let code: String? }
        let error: E
    }

    // MARK: - 共享 Session(复用 TCP 连接,避免每次请求重建)
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 180
        cfg.timeoutIntervalForResource = 360
        return URLSession(configuration: cfg)
    }()

    // MARK: - 调用

    /// 发起 chat 请求
    /// - Parameters:
    ///   - systemPrompt: system 角色提示
    ///   - userPrompt: user 角色提示
    ///   - temperature: 创意度,排版任务给低一点(0.3)
    ///   - timeout: 网络超时(默认 180s,markdown 排版可能比较慢)
    /// - Returns: 模型返回的文本(choices[0].message.content)
    func chat(
        systemPrompt: String,
        userPrompt: String,
        temperature: Double = 0.3,
        timeout: TimeInterval = 180
    ) async throws -> String {
        guard LLMConfig.isReady else { throw LLMError.notConfigured }
        guard let url = LLMConfig.chatCompletionsURL else { throw LLMError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(LLMConfig.apiKey)", forHTTPHeaderField: "Authorization")

        let body = ChatRequest(
            model: LLMConfig.model,
            messages: [
                ChatMessage(role: "system", content: systemPrompt),
                ChatMessage(role: "user", content: userPrompt),
            ],
            temperature: temperature,
            stream: false
        )
        req.httpBody = try JSONEncoder().encode(body)
        req.timeoutInterval = timeout

        let (data, resp) = try await Self.session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw LLMError.http(-1, "无 HTTP 响应")
        }

        guard (200..<300).contains(http.statusCode) else {
            // 尝试解 error.message
            let msg: String = {
                if let e = try? JSONDecoder().decode(APIError.self, from: data),
                   let m = e.error.message { return m }
                return String(data: data, encoding: .utf8) ?? "(无响应体)"
            }()
            throw LLMError.http(http.statusCode, msg)
        }

        let parsed: ChatResponse
        do {
            parsed = try JSONDecoder().decode(ChatResponse.self, from: data)
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw LLMError.decodeFailed(raw.prefix(200).description)
        }

        guard let content = parsed.choices.first?.message.content,
              !content.isEmpty else {
            throw LLMError.emptyResponse
        }
        return content
    }

    /// 测试连通性(发一个最小请求)
    func testConnection() async throws -> String {
        try await chat(
            systemPrompt: "你是助手。",
            userPrompt: "请只回复\"ok\"两个字。",
            temperature: 0,
            timeout: 30
        )
    }
}
