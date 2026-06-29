import Foundation

/// 文件路径集中管理：避免各处硬编码
enum FileStorage {
    /// App 数据根目录（数据库/配置/模型/二进制）
    static var appSupportDirectory: URL {
        let appSupport: URL
        if let url = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) {
            appSupport = url
        } else {
            // 沙箱异常时回退到临时目录(至少不 crash)
            appSupport = FileManager.default.temporaryDirectory
        }
        let dir = appSupport.appendingPathComponent("DouyinCollector", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// SwiftData 数据库
    static var storeURL: URL { appSupportDirectory.appendingPathComponent("store.sqlite") }

    /// yt-dlp 二进制（运行时检测）
    static var ytDlpURL: URL { appSupportDirectory.appendingPathComponent("yt-dlp") }

    /// 用户级敏感配置根目录:`~/.leif/douyin-collector/`
    /// (cookie / llm.json 等不进仓库的敏感资源都放这里,权限 0700)
    static var leifDirectory: URL {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let dir = URL(fileURLWithPath: home)
            .appendingPathComponent(".leif")
            .appendingPathComponent("douyin-collector", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        return dir
    }

    /// cookie 文件（Netscape 格式）
    /// 优先读 `~/.leif/douyin-collector/cookies.txt`;写入也在那里
    static var cookieFileURL: URL { leifDirectory.appendingPathComponent("cookies.txt") }

    /// Whisper 模型目录
    static var modelsDirectory: URL {
        let dir = appSupportDirectory.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 视频下载根目录（~/Movies/DouyinCollector）
    static var downloadDirectory: URL {
        let movies = try? FileManager.default.url(
            for: .moviesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let base = movies ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("DouyinCollector", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 单个博主的下载目录
    static func bloggerDirectory(_ nickname: String) -> URL {
        // 清理文件名非法字符
        let safe = nickname.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\0", with: "")
        let dir = downloadDirectory.appendingPathComponent(safe, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// TXT 导出目录 —— 与 mp4 同目录,方便 Finder 一次定位
    /// (历史上 TXT 在 bloggerDirectory/TXT/ 子目录,App 启动时会迁移到这里)
    static func transcriptDirectory(_ nickname: String) -> URL {
        bloggerDirectory(nickname)
    }

    /// 历史遗留的 TXT 子目录(仅用于一次性迁移)
    static func legacyTranscriptDirectory(_ nickname: String) -> URL {
        bloggerDirectory(nickname).appendingPathComponent("TXT", isDirectory: true)
    }

    /// 临时音频目录（whisper 输入）
    static var tempAudioDirectory: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DouyinCollector-audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 文件命名:YYYYMMDD-清洗标题

    /// 把 Date 转成 8 位日期前缀(yyyyMMdd)
    /// 无日期时回退到 "00000000" —— 与 awemeId 组合后仍能保证唯一(base name 自带 awemeId 后缀)
    static func datePrefix(_ date: Date?) -> String {
        guard let date else { return "00000000" }
        let cal = Calendar(identifier: .gregorian)
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 深度清洗标题:只保留汉字、字母、数字 —— 去 # 标签、emoji、标点、空格
    /// 限长 80 字符防止路径超限
    static func sanitizeTitle(_ raw: String) -> String {
        // 1. 截到第一个 " #" 前(老的 cleanTitle 语义,去抖音标签尾巴)
        var trimmed = raw
        if let r = trimmed.range(of: " #") { trimmed = String(trimmed[..<r.lowerBound]) }
        if trimmed.hasSuffix("#") { trimmed = String(trimmed.dropLast()) }

        // 2. 只保留汉字 + 字母 + 数字(其余字符全部丢弃)
        var out = ""
        for scalar in trimmed.unicodeScalars {
            if Self.isKeptScalar(scalar) {
                out.unicodeScalars.append(scalar)
            }
        }

        // 3. 限长 80 字符(粗略按字符计,UTF-8 路径上限约 255 字节,留余量)
        if out.count > 80 {
            out = String(out.prefix(80))
        }

        // 4. 空标题兜底
        return out.isEmpty ? "untitled" : out
    }

    /// 一个 scalar 是否值得保留:汉字、拉丁字母、阿拉伯数字
    private static func isKeptScalar(_ s: Unicode.Scalar) -> Bool {
        // CJK 统一汉字主区 + 扩展 A
        if (0x4E00...0x9FFF).contains(s.value) { return true }
        if (0x3400...0x4DBF).contains(s.value) { return true }
        // 拉丁字母
        if (0x0041...0x005A).contains(s.value) { return true } // A-Z
        if (0x0061...0x007A).contains(s.value) { return true } // a-z
        // 数字
        if (0x0030...0x0039).contains(s.value) { return true } // 0-9
        return false
    }

    /// 生成基础文件名(不含扩展名):"YYYYMMDD-清洗标题"
    /// mp4 / txt 都使用同一个 baseName,Finder 中天然并排
    static func videoBaseName(publishDate: Date?, title: String) -> String {
        let prefix = datePrefix(publishDate)
        let clean = sanitizeTitle(title)
        return "\(prefix)-\(clean)"
    }

    // MARK: - 迁移

    /// 一次性迁移:把每个博主目录下旧的 TXT/ 子文件夹里的 *.txt 移到博主根目录
    /// (与 mp4 同层,Finder 一次定位即可看到视频和文本)
    /// - 幂等:目标已存在则跳过,不覆盖
    /// - 迁移完空 TXT/ 子目录会被删除
    /// - 返回值:(迁移成功数, 跳过数)
    @discardableResult
    static func migrateLegacyTranscriptFolders() -> (moved: Int, skipped: Int) {
        let fm = FileManager.default
        var moved = 0
        var skipped = 0

        let root = downloadDirectory
        guard let bloggerDirs = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }

        for bloggerDir in bloggerDirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: bloggerDir.path, isDirectory: &isDir), isDir.boolValue else { continue }

            let legacyTXT = bloggerDir.appendingPathComponent("TXT", isDirectory: true)
            guard fm.fileExists(atPath: legacyTXT.path, isDirectory: &isDir), isDir.boolValue else { continue }

            // 列出 TXT/ 下所有 *.txt
            guard let txts = try? fm.contentsOfDirectory(
                at: legacyTXT,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for src in txts where src.pathExtension.lowercased() == "txt" {
                let dst = bloggerDir.appendingPathComponent(src.lastPathComponent)
                if fm.fileExists(atPath: dst.path) {
                    skipped += 1
                    continue
                }
                do {
                    try fm.moveItem(at: src, to: dst)
                    moved += 1
                } catch {
                    skipped += 1
                }
            }

            // 若 TXT/ 已空则清掉
            if let remaining = try? fm.contentsOfDirectory(atPath: legacyTXT.path), remaining.isEmpty {
                try? fm.removeItem(at: legacyTXT)
            }
        }

        return (moved, skipped)
    }

    /// 描述一个待迁移的视频条目(从 SwiftData 拉出来,交给迁移函数处理)
    struct VideoMigrationItem {
        let awemeId: String
        let bloggerNickname: String
        let newBaseName: String     // 由调用方算好:FileStorage.videoBaseName(...)
    }

    /// 把博主目录下老命名(以 awemeId 开头)的 mp4 / txt 重命名为新 baseName
    /// - 幂等:新文件名已存在则跳过
    /// - 仅匹配 "awemeId" 或 "awemeId.xxx" 开头的文件,避免误伤
    /// - 返回值:(重命名成功数, 跳过数, 更新过 localPath 的 awemeId 映射)
    /// - 注意:不直接修改 SwiftData,把"需要更新 localPath 的"映射返回给调用方
    @discardableResult
    static func migrateLegacyFilenames(
        items: [VideoMigrationItem]
    ) -> (renamed: Int, skipped: Int, localPathUpdates: [String: String]) {
        let fm = FileManager.default
        var renamed = 0
        var skipped = 0
        var localPathUpdates: [String: String] = [:]

        // 按博主分组,减少重复列目录
        var grouped: [String: [VideoMigrationItem]] = [:]
        for it in items {
            grouped[it.bloggerNickname, default: []].append(it)
        }

        for (nickname, group) in grouped {
            let dir = bloggerDirectory(nickname)
            guard let files = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            // 构建 awemeId -> [URL] 索引(可能有 mp4 / txt 多个文件同前缀)
            // 老格式严格是 "{awemeId}.xxx" 或恰好是 "{awemeId}"
            for item in group {
                let id = item.awemeId
                let oldFiles = files.filter { url in
                    let name = url.lastPathComponent
                    // 必须是 "{id}" 或 "{id}.xxx",不能是 "20260315-标题..." 之类(避免重复命中)
                    if name == id { return true }
                    if name.hasPrefix("\(id).") { return true }
                    return false
                }
                guard !oldFiles.isEmpty else { continue }

                for src in oldFiles {
                    // 保留扩展名,替换 base 部分为 newBaseName
                    let ext = src.pathExtension
                    let newName = ext.isEmpty ? item.newBaseName : "\(item.newBaseName).\(ext)"
                    let dst = dir.appendingPathComponent(newName)

                    // 同名跳过(不覆盖)
                    if fm.fileExists(atPath: dst.path) {
                        skipped += 1
                        continue
                    }
                    do {
                        try fm.moveItem(at: src, to: dst)
                        renamed += 1
                        // 视频文件(mp4 / mov / webm 等)需要更新 localPath
                        if isVideoExtension(ext) {
                            localPathUpdates[id] = dst.path
                        }
                    } catch {
                        skipped += 1
                    }
                }
            }
        }

        return (renamed, skipped, localPathUpdates)
    }

    private static func isVideoExtension(_ ext: String) -> Bool {
        let lower = ext.lowercased()
        return ["mp4", "mov", "webm", "mkv", "m4v"].contains(lower)
    }
}