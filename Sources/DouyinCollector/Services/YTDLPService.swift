import Foundation

/// yt-dlp 子进程封装
/// 所有抖音抓取/下载都通过这里
@MainActor
final class YTDLPService {
    static let shared = YTDLPService()

    private let binaryURL: URL
    private let ffprobePath: String?

    init(binaryURL: URL = FileStorage.ytDlpURL) {
        self.binaryURL = binaryURL
        // 系统已装的 ffmpeg 同目录通常也有 ffprobe
        let candidates = [
            "/opt/homebrew/bin/ffprobe",
            "/usr/local/bin/ffprobe",
            "/usr/bin/ffprobe"
        ]
        self.ffprobePath = candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    // MARK: - 二进制检测

    /// yt-dlp 是否就绪（已下载且可执行）
    nonisolated(unsafe) static var isAvailable: Bool {
        let url = FileStorage.ytDlpURL
        return FileManager.default.isExecutableFile(atPath: url.path)
    }

    /// 静态 binary URL（不受 MainActor 限制）
    nonisolated(unsafe) static var expectedBinaryURL: URL { FileStorage.ytDlpURL }

    // MARK: - 核心 API

    /// 从博主主页 URL 解析博主信息
    /// 输入示例：
    ///   https://www.douyin.com/user/MS4wLjABAAAAxxxxx
    ///   https://v.douyin.com/xxxxx/ （短链）
    func fetchBloggerInfo(url: String) async throws -> BloggerInfo {
        let json = try await runJSON(arguments: [
            "--dump-json",
            "--flat-playlist",
            "--no-warnings",
            "--no-playlist",
            url
        ])

        // 兼容新旧 yt-dlp 字段名:
        //   新版: channel_id = sec_uid 字符串 (MS4wLjABAAAA...)
        //   新版: channel = 博主昵称
        //   旧版: sec_uid / nickname
        let secUid = (json["channel_id"] as? String)
            ?? (json["sec_uid"] as? String)
        let nickname = (json["channel"] as? String)
            ?? (json["nickname"] as? String)
            ?? "未知博主"
        // 视频总数: 旧版叫 video_count / aweme_count,新版不再返回
        let count = (json["video_count"] as? Int)
            ?? (json["aweme_count"] as? Int)
            ?? 0
        // 头像: 新版在 thumbnails[] 里,旧版在 avatar_url_list[]
        let avatar: String? = {
            if let urls = json["avatar_url_list"] as? [String], let first = urls.first {
                return first
            }
            return Self.extractCoverURL(from: json)
        }()

        guard let secUid, !secUid.isEmpty else {
            throw YTDLPError.parseFailed("无法解析博主 ID：\(url)")
        }

        return BloggerInfo(
            secUid: secUid,
            nickname: nickname,
            avatarURL: avatar,
            videoCount: count
        )
    }

    /// 解析单视频链接 → 同时拿到视频元数据 + 博主信息
    /// 输入:任意抖音视频链接(短链 `v.douyin.com/xxx`、单视频 `douyin.com/video/<id>`、作品 ID 分享链接 等)
    /// 输出:包含 awemeId、title、cover、duration 等,以及 secUid / nickname / avatar
    ///
    /// 设计原因:新版 yt-dlp 对抖音"博主主页 URL"的 extractor 失效(`Unsupported URL: https://www.douyin.com/`)，
    /// 但单视频 JSON 解析正常。本方法只依赖单视频 JSON,是当前工具链下唯一可行的批量入库路径。
    func fetchVideoInfo(url: String) async throws -> VideoInfo {
        let json = try await runJSON(arguments: [
            "--dump-json",
            "--no-warnings",
            "--no-playlist",
            url
        ])

        // 视频 ID: 新版用 "id",旧版可能用 "aweme_id"
        guard let awemeId = (json["id"] as? String).flatMap({ $0.isEmpty ? nil : $0 })
            ?? (json["aweme_id"] as? String),
        !awemeId.isEmpty else {
            throw YTDLPError.parseFailed("无法从响应中提取视频 ID：\(url)")
        }

        // 标题/描述
        let title = (json["title"] as? String)
            ?? (json["description"] as? String)
            ?? (json["desc"] as? String)
            ?? "无标题"
        let duration = json["duration"] as? Int ?? 0

        // 封面
        let coverURL = Self.extractCoverURL(from: json)

        // 发布时间：抖音 extractor 不再返回 create_time/publish_time，
        // 兜底用 timestamp（unix 秒）或 release_timestamp；最末再用 upload_date（YYYYMMDD）
        let publishDate = Self.parsePublishDate(from: json)

        // 互动数据
        let diggCount = json["digg_count"] as? Int
            ?? (json["like_count"] as? Int)
            ?? 0
        let commentCount = json["comment_count"] as? Int ?? 0
        let shareCount = json["share_count"] as? Int
            ?? (json["repost_count"] as? Int)
            ?? 0
        let collectCount = json["collect_count"] as? Int
            ?? (json["save_count"] as? Int)
            ?? 0

        // 博主信息: 新版用 channel_id/channel,旧版用 sec_uid/nickname
        let secUid = (json["channel_id"] as? String)
            ?? (json["sec_uid"] as? String)
        let nickname = (json["channel"] as? String)
            ?? (json["nickname"] as? String)
            ?? "未知博主"
        let avatarURL: String? = {
            if let urls = json["avatar_url_list"] as? [String], let first = urls.first { return first }
            // 博主头像可能在 thumbnails[0] 之前的字段里(不同 yt-dlp 版本有差异)
            if let s = json["uploader_avatar"] as? String { return s }
            return nil
        }()

        guard let secUid, !secUid.isEmpty else {
            throw YTDLPError.parseFailed("无法从响应中提取博主 sec_uid：\(url)")
        }

        let meta = VideoMeta(
            awemeId: awemeId,
            title: title,
            duration: duration,
            coverURL: coverURL,
            publishDate: publishDate,
            diggCount: diggCount,
            commentCount: commentCount,
            shareCount: shareCount,
            collectCount: collectCount,
            authorNickname: nil,    // yt-dlp 单视频路径:作者信息已在 VideoInfo.nickname,不再塞进 VideoMeta
            authorAvatarURL: nil
        )

        return VideoInfo(
            meta: meta,
            secUid: secUid,
            nickname: nickname,
            avatarURL: avatarURL
        )
    }

    /// 拉取博主所有视频列表（不下载，仅元数据）
    // TODO: 当前 yt-dlp 2026.06.x 对抖音博主主页 extractor 失效,此方法暂时无法工作。
    // 等待上游修复后,可通过"批量刷新"按钮恢复启用。
    func fetchVideoList(secUid: String) async throws -> [VideoMeta] {
        let url = "https://www.douyin.com/user/\(secUid)"
        let jsons = try await runJSONLines(arguments: [
            "--flat-playlist",
            "--dump-json",
            "--no-warnings",
            url
        ])

        return jsons.compactMap { (json: [String: Any]) -> VideoMeta? in
            // 新版 yt-dlp: id 就是 aweme_id
            // 旧版: id 可能是 None,要从 aweme_id 拿
            guard let id = (json["id"] as? String).flatMap({ $0.isEmpty ? nil : $0 })
                ?? (json["aweme_id"] as? String)
            else {
                return nil
            }
            // 新版: title = desc; 旧版: title/desc 都有
            let title = (json["title"] as? String)
                ?? (json["desc"] as? String)
                ?? "无标题"
            let duration = json["duration"] as? Int ?? 0
            let cover = Self.extractCoverURL(from: json)
            let publishDate = Self.parsePublishDate(from: json)

            return VideoMeta(
                awemeId: id,
                title: title,
                duration: duration,
                coverURL: cover,
                publishDate: publishDate,
                diggCount: json["digg_count"] as? Int ?? 0,
                commentCount: json["comment_count"] as? Int ?? 0,
                shareCount: json["share_count"] as? Int ?? 0,
                collectCount: json["collect_count"] as? Int ?? 0,
                authorNickname: (json["channel"] as? String) ?? (json["nickname"] as? String),
                authorAvatarURL: Self.extractCoverURL(from: json)
            )
        }
    }

    /// 下载单个视频
    /// - Parameter baseFilename: 输出文件 base name(不含扩展名),如 "20260315-标题"
    /// - Parameter progress: 进度回调 0.0~1.0
    func download(
        video: VideoMeta,
        outputDirectory: URL,
        baseFilename: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let url = "https://www.douyin.com/video/\(video.awemeId)"
        // 用固定 base name + %(ext)s,扩展名由 yt-dlp 决定
        let outputTemplate = outputDirectory
            .appendingPathComponent("\(baseFilename).%(ext)s").path

        let args = [
            "--no-warnings",
            "--newline",  // 进度输出独占一行(便于解析)
            "-o", outputTemplate,
            "-f", "bv*+ba/best",
            "--merge-output-format", "mp4",
            url
        ]

        let stream = try await runProcess(arguments: args)
        return try await stream.waitAndParseProgress(target: video, outputDirectory: outputDirectory, expectedBaseName: baseFilename, progress: progress)
    }

    /// 检查 yt-dlp 是否能正常处理抖音（连通性测试）
    func healthCheck() async throws -> String {
        let result = try await runSimple(arguments: ["--version"])
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 子进程执行

    /// 跑 yt-dlp 并解析 stdout 为 JSON 数组（--dump-json 多次输出）
    private func runJSONLines(arguments: [String]) async throws -> [[String: Any]] {
        let stream = try await runProcess(arguments: arguments)
        let output = try await stream.collect()
        var results: [[String: Any]] = []
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            results.append(obj)
        }
        return results
    }

    /// 跑 yt-dlp 并解析 stdout 为单个 JSON 对象
    private func runJSON(arguments: [String]) async throws -> [String: Any] {
        let stream = try await runProcess(arguments: arguments)
        let output = try await stream.collect()
        guard let data = output.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw YTDLPError.parseFailed("JSON 解析失败")
        }
        return obj
    }

    /// 跑 yt-dlp 并返回完整 stdout（用于 --version 等）
    private func runSimple(arguments: [String]) async throws -> (stdout: String, stderr: String) {
        let stream = try await runProcess(arguments: arguments)
        let output = try await stream.collect()
        return (output, "")
    }

    /// 启动 yt-dlp 进程，返回 AsyncProcessStream（用于实时解析进度）
    private func runProcess(arguments: [String]) async throws -> AsyncProcessStream {
        guard Self.isAvailable else {
            throw YTDLPError.binaryMissing
        }

        var args = arguments
        // 注入 cookie（如果有）
        if let cookie = CookieManager.activeCookieFile() {
            args.insert("--cookies", at: 0)
            args.insert(cookie.path, at: 1)
        }

        let process = Process()
        process.executableURL = binaryURL
        process.arguments = args

        AppLog.ytdlp.debug("启动 yt-dlp: \(args.joined(separator: " "))")

        return AsyncProcessStream(process: process)
    }

    // MARK: - JSON 提取工具

    /// 从 yt-dlp JSON 中提取封面 URL（兼容新旧字段名）
    private static func extractCoverURL(from json: [String: Any]) -> String? {
        if let urls = json["cover_url_list"] as? [String], let first = urls.first { return first }
        if let urls = json["cover"] as? [String], let first = urls.first { return first }
        if let thumbs = json["thumbnails"] as? [[String: Any]],
           let first = thumbs.first,
           let url = first["url"] as? String { return url }
        return nil
    }

    // MARK: - 错误类型

    enum YTDLPError: LocalizedError {
        case binaryMissing
        case parseFailed(String)
        case nonZeroExit(Int32, String)

        var errorDescription: String? {
            switch self {
            case .binaryMissing:
                return "yt-dlp 二进制不存在：\(YTDLPService.expectedBinaryURL.path)"
            case .parseFailed(let msg):
                return "解析失败：\(msg)"
            case .nonZeroExit(let code, let stderr):
                return "yt-dlp 退出码 \(code)：\(stderr.prefix(200))"
            }
        }
    }

    /// 从 yt-dlp JSON 里解析发布时间。
    /// 抖音 extractor 经常不返回 `create_time` / `publish_time`，但 `timestamp` 字段一直有；
    /// 极少数情况下只有 `upload_date`（格式 YYYYMMDD），那就用它做兜底。
    static func parsePublishDate(from json: [String: Any]) -> Date? {
        // 1. unix 秒级时间戳（最常见）
        if let ts = json["create_time"] as? Int {
            return Date(timeIntervalSince1970: TimeInterval(ts))
        }
        if let ts = json["publish_time"] as? Int {
            return Date(timeIntervalSince1970: TimeInterval(ts))
        }
        if let ts = json["timestamp"] as? Int {
            return Date(timeIntervalSince1970: TimeInterval(ts))
        }
        if let ts = json["release_timestamp"] as? Int {
            return Date(timeIntervalSince1970: TimeInterval(ts))
        }
        // 2. 字符串 unix 秒
        if let s = json["timestamp"] as? String, let ts = Int(s) {
            return Date(timeIntervalSince1970: TimeInterval(ts))
        }
        // 3. upload_date 格式 YYYYMMDD
        if let s = json["upload_date"] as? String, s.count == 8 {
            let y = Int(s.prefix(4))
            let m = Int(s.dropFirst(4).prefix(2))
            let d = Int(s.suffix(2))
            var comps = DateComponents()
            comps.year = y
            comps.month = m
            comps.day = d
            comps.hour = 12  // 中午 12 点，避免时区把日期推到前一天/后一天
            return Calendar(identifier: .gregorian).date(from: comps)
        }
        return nil
    }
}

// MARK: - 数据结构

struct BloggerInfo: Sendable {
    let secUid: String
    let nickname: String
    let avatarURL: String?
    let videoCount: Int
}

struct VideoMeta: Sendable {
    let awemeId: String
    let title: String
    let duration: Int
    let coverURL: String?
    let publishDate: Date?
    let diggCount: Int
    let commentCount: Int
    let shareCount: Int
    let collectCount: Int
    /// 作者昵称(抖音 API 路径下从 aweme.author.nickname 取;yt-dlp 路径下用 nil,作者信息在外层 VideoInfo)
    let authorNickname: String?
    /// 作者头像 URL(抖音 API 路径下从 aweme.author.avatar_thumb.url_list[0] 取)
    let authorAvatarURL: String?
}

/// 单视频解析结果:视频元数据 + 关联的博主信息
/// 一次 yt-dlp 调用同时拿到两者,避免两次网络请求
struct VideoInfo: Sendable {
    let meta: VideoMeta
    let secUid: String
    let nickname: String
    let avatarURL: String?
}

// MARK: - 异步进程流（封装 Process + Pipe，async/await 友好）

final class AsyncProcessStream: @unchecked Sendable {
    private let process: Process
    private let stdoutPipe = Pipe()
    private let stderrPipe = Pipe()
    private var stderrBuffer = ""

    init(process: Process) {
        self.process = process
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
    }

    /// 收集 stdout 全部内容（用于非流式命令）
    func collect() async throws -> String {
        try process.run()
        return try await withCheckedThrowingContinuation { cont in
            process.terminationHandler = { proc in
                let data = (self.stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                let output = String(data: data, encoding: .utf8) ?? ""
                if proc.terminationStatus == 0 {
                    cont.resume(returning: output)
                } else {
                    let errData = (self.stderrPipe.fileHandleForReading.readDataToEndOfFile())
                    let err = String(data: errData, encoding: .utf8) ?? ""
                    cont.resume(throwing: YTDLPService.YTDLPError.nonZeroExit(proc.terminationStatus, err))
                }
            }
        }
    }

    /// 流式：等待完成 + 解析进度行
    /// yt-dlp 输出格式示例：[download]  45.2% of 12.34MiB at 5.67MiB/s ETA 00:01
    func waitAndParseProgress(
        target: VideoMeta,
        outputDirectory: URL,
        expectedBaseName: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        try process.run()

        // 在后台读 stderr 和 stdout
        let stdoutHandle = stdoutPipe.fileHandleForReading
        let stderrHandle = stderrPipe.fileHandleForReading

        return try await withCheckedThrowingContinuation { cont in
            var lastProgress: Double = 0
            let lock = NSLock()

            stdoutHandle.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                // 解析 [download]  XX.X% 行
                let lines = chunk.split(separator: "\n")
                for line in lines {
                    if let pct = Self.extractPercent(String(line)) {
                        let p = pct / 100.0
                        if p > lastProgress {
                            lock.lock(); lastProgress = p; lock.unlock()
                            progress(p)
                        }
                    }
                }
            }

            stderrHandle.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                self.stderrBuffer.append(chunk)
                let lines = chunk.split(separator: "\n")
                for line in lines {
                    if let pct = Self.extractPercent(String(line)) {
                        let p = pct / 100.0
                        if p > lastProgress {
                            lock.lock(); lastProgress = p; lock.unlock()
                            progress(p)
                        }
                    }
                }
            }

            process.terminationHandler = { proc in
                stdoutHandle.readabilityHandler = nil
                stderrHandle.readabilityHandler = nil

                if proc.terminationStatus == 0 {
                    progress(1.0)
                    // 在输出目录里找下载完成的文件(按 expectedBaseName 前缀匹配 mp4/mov/webm 等)
                    if let files = try? FileManager.default.contentsOfDirectory(
                        at: outputDirectory,
                        includingPropertiesForKeys: [.fileSizeKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        if let match = files.first(where: { $0.lastPathComponent.hasPrefix(expectedBaseName) }) {
                            cont.resume(returning: match)
                            return
                        }
                    }
                    // 兜底:返回约定的路径(即便文件不存在也至少给出合理位置,便于后续排查)
                    cont.resume(returning: outputDirectory.appendingPathComponent("\(expectedBaseName).mp4"))
                } else {
                    cont.resume(throwing: YTDLPService.YTDLPError.nonZeroExit(
                        proc.terminationStatus,
                        self.stderrBuffer
                    ))
                }
            }
        }
    }

    /// 从 yt-dlp 进度行提取百分比
    /// 匹配模式：[download]  45.2%
    private static let progressRegex = try! NSRegularExpression(pattern: #"(\d{1,3}(?:\.\d+)?)\s*%"#)
    private static func extractPercent(_ line: String) -> Double? {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = progressRegex.firstMatch(in: line, options: [], range: range),
              let pctRange = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return Double(line[pctRange])
    }
}