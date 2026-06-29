import Foundation
import SQLite3
import CommonCrypto

/// 从浏览器自动提取抖音 cookie（仿 rookiepy，直接读 Chrome/Edge 数据库 + Keychain 解密）
enum DouyinCookieExtractor {

    // MARK: - 公开接口

    struct Source: CaseIterable {
        let name: String
        let cookiePath: String
        let keychainService: String
        let keychainAccount: String

        static let chrome = Source(name: "Chrome", cookiePath: "~/Library/Application Support/Google/Chrome/Default/Cookies", keychainService: "Chrome Safe Storage", keychainAccount: "Chrome")
        static let edge = Source(name: "Edge", cookiePath: "~/Library/Application Support/Microsoft Edge/Default/Cookies", keychainService: "Microsoft Edge Safe Storage", keychainAccount: "Microsoft Edge")
        static let brave = Source(name: "Brave", cookiePath: "~/Library/Application Support/BraveSoftware/Brave-Browser/Default/Cookies", keychainService: "Brave Safe Storage", keychainAccount: "Brave")
        static let arc = Source(name: "Arc", cookiePath: "~/Library/Application Support/Arc/User Data/Default/Cookies", keychainService: "Arc Safe Storage", keychainAccount: "Arc")

        static var allCases: [Source] { [.chrome, .edge, .brave, .arc] }
    }

    static func extractAndImport() throws -> Int {
        for src in Source.allCases {
            let path = NSString(string: src.cookiePath).expandingTildeInPath
            AppLog.cookie.info("检查 \(src.name): \(path)")
            guard FileManager.default.fileExists(atPath: path) else {
                AppLog.cookie.info("  \(src.name) cookie 文件不存在")
                continue
            }

            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("cookie-import-\(UUID().uuidString).sqlite")
            do {
                try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: tmp)
            } catch {
                AppLog.cookie.warning("  复制 cookie 文件失败(浏览器可能正在运行): \(error)")
                continue
            }
            defer { try? FileManager.default.removeItem(at: tmp) }

            guard let key = getEncryptionKey(service: src.keychainService, account: src.keychainAccount) else {
                AppLog.cookie.info("  \(src.name) Keychain 密钥获取失败")
                continue
            }
            AppLog.cookie.info("  \(src.name) Keychain 密钥: \(key.count) bytes")

            let db = try SqliteDB(url: tmp); defer { db.close() }
            let rows = try db.query("SELECT host_key, name, encrypted_value, path, is_secure, expires_utc FROM cookies WHERE host_key LIKE '%douyin%'")
            AppLog.cookie.info("  \(src.name) 找到 \(rows.count) 条 douyin cookie")
            guard !rows.isEmpty else { continue }

            var cookies: [(String,String,String,String,Bool,Int64)] = []
            for row in rows {
                guard let host = row[0] as? String, let name = row[1] as? String,
                      let enc = row[2] as? Data, let path = row[3] as? String,
                      let sec = row[4] as? Int64, let exp = row[5] as? Int64 else { continue }
                guard let plain = decryptChrome(encrypted: enc, key: key) else { continue }
                cookies.append((host, name, plain, path, sec != 0, exp))
            }
            AppLog.cookie.info("  \(src.name) 成功解密 \(cookies.count) 条")
            guard !cookies.isEmpty else { continue }

            var out = "# Netscape HTTP Cookie File\n# From \(src.name)\n\n"
            for c in cookies {
                let domain = c.0.hasPrefix(".") ? c.0 : ".\(c.0)"
                out += "\(domain)\tTRUE\t\(c.3)\t\(c.4 ? "TRUE" : "FALSE")\t\(c.5 > 0 ? String(c.5) : "9999999999")\t\(c.1)\t\(c.2)\n"
            }
            try CookieManager.importNetscapeCookie(out)
            return cookies.count
        }
        throw ExtractionError.noBrowserFound
    }

    static func extractAsNetscape() throws -> String {
        _ = try extractAndImport()
        return ""
    }

    // MARK: - 内部

    private enum ExtractionError: LocalizedError {
        case noBrowserFound
        var errorDescription: String? {
            "未找到已登录抖音的浏览器。请用 Chrome/Edge 登录 douyin.com 后重试。"
        }
    }

    /// Chromium cookie 解密:
    ///   1. v10/v11 prefix (3 bytes) — 去掉
    ///   2. AES-128-CBC 解密 (IV = 16 个空格, 密钥来自 PBKDF2 派生)
    ///   3. 32 字节 SHA256 域名哈希前缀 (Chrome DB v24+) — 剥离
    ///   4. 返回实际 cookie 值（文本直接返回，二进制 base64 编码）
    private static func decryptChrome(encrypted: Data, key: Data) -> String? {
        guard encrypted.count > 3 else { return nil }
        let ct = encrypted.dropFirst(3)
        let iv = Data(repeating: 0x20, count: 16)
        let ol = ct.count + 16
        let ob = UnsafeMutablePointer<UInt8>.allocate(capacity: ol); defer { ob.deallocate() }
        var mv: size_t = 0
        let s = key.withUnsafeBytes { kp in
            iv.withUnsafeBytes { ip in
                ct.withUnsafeBytes { cp in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES128),
                        CCOptions(kCCOptionPKCS7Padding),
                        kp.baseAddress!, kCCKeySizeAES128,
                        ip.baseAddress!,
                        cp.baseAddress!, ct.count,
                        ob, ol,
                        &mv
                    )
                }
            }
        }
        guard s == kCCSuccess else { return nil }
        var plain = Data(bytes: ob, count: mv)

        // Chrome DB v24+: 剥离前 32 字节 SHA256 域名哈希前缀
        if plain.count > 32 {
            plain = plain.dropFirst(32)
        }

        // 尝试 UTF-8 解码
        if let text = String(data: plain, encoding: .utf8), !text.isEmpty {
            return text
        }
        // 二进制值 → base64 编码（Netscape 格式兼容）
        return plain.base64EncodedString()
    }

    private static func getEncryptionKey(service: String, account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseOperationPrompt as String: "DouyinCollector 需要访问浏览器的安全存储来读取抖音 cookie",
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            AppLog.cookie.warning("Keychain 访问失败 (\(service)): status=\(status)")
            return nil
        }
        AppLog.cookie.info("  Keychain 返回 \(data.count) bytes")

        // Chrome/Chromium 将密钥材料以 base64 文本形式存入 Keychain
        let keyStr = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let keyMaterial: Data
        if let decoded = Data(base64Encoded: keyStr), decoded.count >= 16 {
            AppLog.cookie.info("  Keychain base64 解码: \(decoded.count) bytes")
            keyMaterial = decoded
        } else if data.count >= 16 {
            AppLog.cookie.info("  使用原始二进制密钥材料: \(data.count) bytes")
            keyMaterial = data
        } else {
            AppLog.cookie.warning("  Keychain 密钥无效 (\(service)): len=\(data.count)")
            return nil
        }

        // PBKDF2-HMAC-SHA1 派生真正的 AES 密钥
        // Chrome 固定参数: salt="saltysalt", iterations=1003, dkLen=16
        // ⚠️ 必须嵌套 withUnsafeBytes，否则小对象的栈指针会悬空
        let salt = Data("saltysalt".utf8)
        var derivedKey = Data(repeating: 0, count: 16)
        let derived = derivedKey.withUnsafeMutableBytes { dk in
            keyMaterial.withUnsafeBytes { km in
                salt.withUnsafeBytes { sp in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        km.baseAddress!, km.count,
                        sp.baseAddress!, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        1003,
                        dk.baseAddress!, 16
                    )
                }
            }
        }
        guard derived == kCCSuccess else {
            AppLog.cookie.warning("  PBKDF2 派生失败: \(derived)")
            return nil
        }
        AppLog.cookie.info("  PBKDF2 派生成功: \(derivedKey.count) bytes")
        return derivedKey
    }
}

private final class SqliteDB {
    private var db: OpaquePointer?
    init(url: URL) throws { if sqlite3_open(url.path, &db) != SQLITE_OK { throw NSError(domain: "sqlite", code: 1) } }
    func query(_ sql: String) throws -> [[Any?]] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else { throw NSError(domain: "sqlite", code: 2) }
        defer { sqlite3_finalize(s) }
        var rows: [[Any?]] = []
        while sqlite3_step(s) == SQLITE_ROW {
            let count = sqlite3_column_count(s)
            var row: [Any?] = []
            for i in 0..<count {
                switch sqlite3_column_type(s, i) {
                case SQLITE_BLOB:
                    if let ptr = sqlite3_column_blob(s, i) { row.append(Data(bytes: ptr, count: Int(sqlite3_column_bytes(s, i)))) } else { row.append(nil) }
                case SQLITE_TEXT: row.append(String(cString: sqlite3_column_text(s, i)))
                case SQLITE_INTEGER: row.append(sqlite3_column_int64(s, i))
                default: row.append(nil)
                }
            }
            rows.append(row)
        }
        return rows
    }
    func close() { if let db { sqlite3_close(db) } }
}
