import Foundation

/// LLM 配置 —— 文件持久化到 `~/.leif/douyin-collector/llm.json`
/// (不进仓库,权限 0600,所有敏感字段都在这里)
/// 兼容 OpenAI Chat Completions 协议:DeepSeek / 智谱 / Kimi / 阿里 DashScope 等都可
enum LLMConfig {
    // MARK: - 路径

    /// 配置文件路径 —— 用户级目录,跨账号可移植,不走 UserDefaults 也不走 App Support
    static var configFileURL: URL {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        return URL(fileURLWithPath: home)
            .appendingPathComponent(".leif")
            .appendingPathComponent("douyin-collector")
            .appendingPathComponent("llm.json")
    }

    // MARK: - 内存缓存 + 磁盘

    /// 线程安全 cache:setter 立刻刷盘,getter 走内存
    private static let cache = LLMConfigCache()

    private final class LLMConfigCache: @unchecked Sendable {
        private var values: [String: Any]
        private let lock = NSLock()

        init() { values = LLMConfig.loadFromDisk() }

        func get(_ key: String) -> Any? {
            lock.lock(); defer { lock.unlock() }
            return values[key]
        }

        func set(_ key: String, value: Any) {
            lock.lock(); values[key] = value; lock.unlock()
        }

        /// 在锁内直接序列化,返回 Sendable 的 Data —— 避免非 Sendable 字典逃逸
        func encodedSnapshot() -> Data? {
            lock.lock(); defer { lock.unlock() }
            return try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys])
        }
    }

    private static let writeQueue = DispatchQueue(label: "douyin.collector.llm.config", qos: .userInitiated)

    private struct Keys {
        static let enabled = "enabled"
        static let baseURL = "baseURL"
        static let apiKey  = "apiKey"
        static let model   = "model"
    }

    private static func loadFromDisk() -> [String: Any] {
        let url = configFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            // 文件不存在或损坏 —— 用默认值(此时任何 setter 都会自动建文件)
            return [
                Keys.enabled: false,
                Keys.baseURL: "https://api.deepseek.com/v1",
                Keys.apiKey:  "",
                Keys.model:   "deepseek-chat",
            ]
        }
        return json
    }

    private static func persist() {
        let url = configFileURL
        let dir = url.deletingLastPathComponent()
        guard let data = cache.encodedSnapshot() else { return }
        writeQueue.async {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            do {
                try data.write(to: url, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            } catch {
                AppLog.llm.error("llm.json 写入失败: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - 字段

    /// 是否启用 AI 排版(转写完成后是否自动生成 markdown)
    static var enabled: Bool {
        get { (cache.get(Keys.enabled) as? Bool) ?? false }
        set { cache.set(Keys.enabled, value: newValue); persist() }
    }

    /// API 基础地址(不含 /chat/completions)
    static var baseURL: String {
        get { (cache.get(Keys.baseURL) as? String) ?? "https://api.deepseek.com/v1" }
        set { cache.set(Keys.baseURL, value: newValue); persist() }
    }

    /// API Key
    static var apiKey: String {
        get { (cache.get(Keys.apiKey) as? String) ?? "" }
        set { cache.set(Keys.apiKey, value: newValue); persist() }
    }

    /// 模型名(deepseek-chat / glm-4-flash / qwen-plus / gpt-4o-mini …)
    static var model: String {
        get { (cache.get(Keys.model) as? String) ?? "deepseek-chat" }
        set { cache.set(Keys.model, value: newValue); persist() }
    }

    // MARK: - 派生

    /// 配置是否完整(可以发请求)
    static var isReady: Bool {
        !baseURL.trimmingCharacters(in: .whitespaces).isEmpty
        && !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 完整请求 URL: {baseURL}/chat/completions(自动处理尾部 /)
    static var chatCompletionsURL: URL? {
        var s = baseURL.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("/") { s.removeLast() }
        return URL(string: "\(s)/chat/completions")
    }
}