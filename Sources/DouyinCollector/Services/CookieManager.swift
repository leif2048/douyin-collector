import Foundation

/// Cookie 管理：双模式
/// 1. 自动从 Chrome 读取（优先）
/// 2. 手动导入 Netscape 格式 cookie 文件（兜底）
enum CookieManager {
    enum Mode: String, Codable {
        case chrome
        case manual
        case none
    }

    /// 当前生效的 cookie 文件路径（传给 yt-dlp 的 --cookies 参数）
    /// 优先级：manual 文件存在 → Chrome 临时导出 → nil
    static func activeCookieFile() -> URL? {
        let manual = FileStorage.cookieFileURL
        if FileManager.default.fileExists(atPath: manual.path) {
            return manual
        }
        // 暂不支持 Chrome 自动读（需要用户额外授权 Keychain）
        // 在 UI 上明确提示用户用"导出 cookie"方式
        return nil
    }

    /// 当前模式
    static func currentMode() -> Mode {
        if FileManager.default.fileExists(atPath: FileStorage.cookieFileURL.path) {
            return .manual
        }
        return .none
    }

    /// 导入 cookie（自动检测格式:Netscape 或 HTTP header 均可）
    /// - Netscape: `domain\tflag\tpath\tsecure\texpires\tname\tvalue` (7 个 TAB 分隔字段)
    /// - HTTP header: `name=value; name=value` 或 `name=value\nname=value`
    /// 文件权限 0600（仅当前用户可读）
    static func importNetscapeCookie(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CookieError.emptyInput }

        let lines = trimmed.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard !lines.isEmpty else { throw CookieError.noValidLines }

        // 检测格式:如果每行都有 7 个 TAB 分隔字段 → Netscape 格式
        let tabCounts = lines.map { $0.components(separatedBy: "\t").count }
        let isNetscape = tabCounts.allSatisfy { $0 >= 6 }

        let content: String
        if isNetscape {
            content = "# Netscape HTTP Cookie File\n# https://curl.haxx.se/rfc/cookie_spec.html\n# This is a generated file! Do not edit.\n\n"
                + lines.joined(separator: "\n") + "\n"
            AppLog.cookie.info("导入 Netscape 格式 cookie，行数：\(lines.count)")
        } else {
            // 尝试 HTTP header 格式转换: name=value; name=value → Netscape
            let converted = convertHTTPHeaderCookies(text: trimmed)
            guard !converted.isEmpty else {
                throw CookieError.unrecognizedFormat
            }
            content = converted
            AppLog.cookie.info("自动转换 HTTP header 格式 cookie，条目数：\(converted.split(separator:"\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }.count)")
        }

        let url = FileStorage.cookieFileURL
        try content.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// 将 HTTP header 格式的 cookie 转为 Netscape 格式
    /// 输入示例: `name1=value1; name2=value2` 或 `name=value` 每行一个
    /// 输出: 标准 Netscape 格式,domain 默认 .douyin.com
    private static func convertHTTPHeaderCookies(text: String) -> String {
        // 拆分成一个个 key=value 对（支持 ; 或换行分隔）
        let raw = text.replacingOccurrences(of: "\n", with: ";")
        let pairs = raw.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        var result = "# Netscape HTTP Cookie File\n# Auto-converted from HTTP header format\n\n"
        let defaultDomain = ".douyin.com"
        let defaultPath = "/"
        let farFuture = "9999999999"

        for pair in pairs {
            let eqParts = pair.split(separator: "=", maxSplits: 1)
            guard eqParts.count == 2 else { continue }
            let name = eqParts[0].trimmingCharacters(in: .whitespaces)
            let value = eqParts[1].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }
            // domain\tflag\tpath\tsecure\texpires\tname\tvalue
            result += "\(defaultDomain)\tTRUE\t\(defaultPath)\tTRUE\t\(farFuture)\t\(name)\t\(value)\n"
        }
        return result
    }

    /// 读取已保存的 cookie 文件内容
    static func readCookieFile() -> String? {
        guard let data = try? Data(contentsOf: FileStorage.cookieFileURL) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// 删除 cookie 文件
    static func clearCookies() throws {
        let url = FileStorage.cookieFileURL
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
            AppLog.cookie.info("已清除 cookie 文件")
        }
    }

    enum CookieError: LocalizedError {
        case emptyInput
        case noValidLines
        case unrecognizedFormat

        var errorDescription: String? {
            switch self {
            case .emptyInput: return "输入为空"
            case .noValidLines: return "未找到有效的 cookie 行（应至少 1 行）"
            case .unrecognizedFormat: return "无法识别 cookie 格式。请使用:\n1) 浏览器扩展导出 Netscape 格式\n2) 或从开发者工具复制 Cookie 请求头 (name=value; name=value)"
            }
        }
    }
}