import Foundation

/// 抖音 Web API 服务 — 通过 Python 桥接脚本调用抖音接口
///
/// 所有抖音数据获取（除单视频外）都通过这里，替代 yt-dlp 的博主主页提取。
/// 使用 `Process` 调用 `Resources/douyin_api.py`，与现有 yt-dlp 子进程模式一致。
enum DouyinAPIService {

    // MARK: - Python3 路径

    /// 用户自定义 python3 路径（UserDefaults）
    static var customPython3Path: String? {
        get { UserDefaults.standard.string(forKey: "python3_path") }
        set {
            if let path = newValue {
                UserDefaults.standard.set(path, forKey: "python3_path")
            } else {
                UserDefaults.standard.removeObject(forKey: "python3_path")
            }
        }
    }

    /// 自动检测 python3 路径（优先使用自定义路径）
    static func detectPython3() -> String? {
        // 1. 用户自定义路径
        if let custom = customPython3Path,
           !custom.isEmpty,
           FileManager.default.isExecutableFile(atPath: custom) {
            return custom
        }
        // 2. 优先 Homebrew Python（更稳定），再试其他
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/local/opt/python@3/bin/python3",
            "/usr/bin/python3",
        ]
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        // 兜底: 尝试 which
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        task.arguments = ["which", "python3"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let path = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !path.isEmpty && FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        } catch {}
        return nil
    }

    /// 桥接脚本路径（打包在 App Bundle Resources 中，开发时回退到源码目录）
    static var scriptURL: URL? {
        // 1. App Bundle（生产环境）
        if let url = Bundle.main.url(forResource: "douyin_api", withExtension: "py") {
            return url
        }
        // 2. SPM build 产物 bundle
        let buildBundlePath = Bundle.main.bundlePath + "/../DouyinCollector_DouyinCollector.bundle/douyin_api.py"
        if FileManager.default.fileExists(atPath: buildBundlePath) {
            return URL(fileURLWithPath: buildBundlePath)
        }
        // 3. 源码目录回退（swift run 开发模式）
        let srcPath = Bundle.main.bundlePath + "/../../Sources/DouyinCollector/Resources/douyin_api.py"
        if FileManager.default.fileExists(atPath: srcPath) {
            return URL(fileURLWithPath: srcPath)
        }
        return nil
    }

    // MARK: - 错误类型

    enum APIError: LocalizedError {
        case python3NotFound
        case scriptNotFound
        case subprocessFailed(Int32, String)
        case parseFailed(String)
        case apiError(String)
        case noCookies

        var errorDescription: String? {
            switch self {
            case .python3NotFound:
                return "未找到 Python 3，请运行 xcode-select --install 或 brew install python3"
            case .scriptNotFound:
                return "桥接脚本 douyin_api.py 未找到，请检查 App Bundle"
            case .subprocessFailed(let code, let stderr):
                return "Python 脚本退出码 \(code)：\(stderr.prefix(200))"
            case .parseFailed(let msg):
                return "JSON 解析失败：\(msg)"
            case .apiError(let msg):
                return "抖音 API 错误：\(msg)"
            case .noCookies:
                return "未配置 Cookie，请先在账号设置中导入"
            }
        }
    }

    // MARK: - 博主信息
    // 注意:博主昵称 / 头像现在由 parseAweme 统一从 aweme.author 字段提取,
    // 调用方(BloggerAddView.addByHomepage)直接用 videos.first?.authorNickname,
    // 无需再单独发一次 count=1 的 API 请求。

    // MARK: - 核心 API

    /// 获取博主全部视频列表（分页合并）
    /// - Parameters:
    ///   - secUid: 博主 sec_uid
    ///   - onProgress: 进度回调 (done, total)，total 可能为 0（未知总数）
    /// - Returns: VideoMeta 数组
    static func fetchPostList(
        secUid: String,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> [VideoMeta] {
        guard let python3 = detectPython3() else {
            throw APIError.python3NotFound
        }
        guard let script = scriptURL else {
            throw APIError.scriptNotFound
        }

        let cookiePath = CookieManager.activeCookieFile()?.path ?? ""

        let args = [
            python3,
            script.path,
            "post_list",
            secUid,
            "--all",
            "--max-pages", "100",  // 最多 100 页 (~1800 个视频),覆盖大型博主
            "--cookie-file", cookiePath
        ]

        AppLog.api.debug("启动 douyin_api: \(args.joined(separator: " "))")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: python3)
        process.arguments = Array(args.dropFirst())  // 去掉 python3 自身

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        // 总超时 180 秒（3 分钟），防止无限阻塞
        let timeoutTask = Task {
            try? await Task.sleep(nanoseconds: 180_000_000_000)
            if process.isRunning {
                process.terminate()
                AppLog.api.warning("douyin_api 超时，已强制终止")
            }
        }

        // ⚠️ 必须在进程运行时异步读取 stdout/stderr，否则大 JSON 输出会撑爆管道导致死锁
        var stdoutData = Data()
        var stderrLines = [String]()
        let stdoutHandle = stdoutPipe.fileHandleForReading
        let stderrHandle = stderrPipe.fileHandleForReading

        stdoutHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { stdoutData.append(chunk) }
        }
        stderrHandle.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            for line in chunk.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                stderrLines.append(String(trimmed))
                if trimmed.hasPrefix("PROGRESS:"), let onProgress {
                    let parts = trimmed.dropFirst("PROGRESS:".count).split(separator: ":")
                    if parts.count == 2,
                       let done = Int(parts[0]),
                       let total = Int(parts[1]) {
                        onProgress(done, total)
                    }
                }
            }
        }

        process.waitUntilExit()
        // ⚠️ 读取 stdout 管道中可能剩余的缓冲数据（readabilityHandler 可能有竞态遗漏最后几块）
        if let remaining = try? stdoutHandle.readToEnd() { stdoutData.append(remaining) }
        stdoutHandle.readabilityHandler = nil
        stderrHandle.readabilityHandler = nil
        timeoutTask.cancel()

        let stdoutStr = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderrStr = stderrLines.joined(separator: "\n")

        if process.terminationStatus != 0 {
            throw APIError.subprocessFailed(process.terminationStatus, stderrStr)
        }

        guard let jsonData = stdoutStr.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else {
            throw APIError.parseFailed("非 JSON 输出")
        }

        if let status = json["status"] as? String, status != "ok" {
            let msg = json["message"] as? String ?? "未知错误"
            throw APIError.apiError(msg)
        }
        if let statusCode = json["status_code"] as? Int, statusCode != 0 {
            let msg = json["status_msg"] as? String ?? "未知错误"
            throw APIError.apiError(msg)
        }

        guard let awemeList = json["aweme_list"] as? [[String: Any]] else {
            return []
        }

        return awemeList.compactMap { parseAweme($0) }
    }

    /// 获取博主一页视频列表
    ///
    /// 关键:Python 子进程的 `process.waitUntilExit()` 是同步阻塞调用,
    /// 直接在 async 函数里调用会跑到调用者 actor 上。
    /// AppState 是 @MainActor,从主线程调这里会冻结整个 UI(进度条不更新、菜单无响应)。
    /// 用 `Task.detached` 把同步阻塞代码放到全局线程池,MainActor 仅等待结果,不阻塞。
    ///
    /// 另外加 60s 硬超时:Python 调用 Node 签名 (`generate_abogus`) 用 `subprocess.run(stdout=PIPE)` 有
    /// pipe 死锁风险(Node 输出超过 64KB 时 Python 卡在 read,Node 卡在 write,timeout 不触发),
    /// 导致整个 Python 进程挂起。Swift 侧 60s 后强 kill 兜底。
    static func fetchPostPage(
        secUid: String,
        maxCursor: Int = 0,
        count: Int = 18
    ) async throws -> (videos: [VideoMeta], hasMore: Bool, nextCursor: Int) {
        guard let python3 = detectPython3() else {
            throw APIError.python3NotFound
        }
        guard let script = scriptURL else {
            throw APIError.scriptNotFound
        }

        let cookiePath = CookieManager.activeCookieFile()?.path ?? ""

        // 60s 硬超时 —— 防止 Python / Node 死锁时无限等待
        let hardTimeout: TimeInterval = 60

        return try await withThrowingTaskGroup(of: (videos: [VideoMeta], hasMore: Bool, nextCursor: Int).self) { group in
            // 任务 1:实际跑 Python 子进程
            group.addTask {
                try await Task.detached(priority: .userInitiated) {
                    let args = [
                        python3,
                        script.path,
                        "post_list",
                        secUid,
                        "--max-cursor", "\(maxCursor)",
                        "--count", "\(count)",
                        "--cookie-file", cookiePath
                    ]

                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: python3)
                    process.arguments = Array(args.dropFirst())

                    let stdoutPipe = Pipe()
                    let stderrPipe = Pipe()
                    process.standardOutput = stdoutPipe
                    process.standardError = stderrPipe

                    AppLog.api.debug("启动 douyin_api (single page): \(args.joined(separator: " "))")

                    try process.run()
                    process.waitUntilExit()

                    let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    let stdoutStr = String(data: stdoutData, encoding: .utf8) ?? ""
                    let stderrStr = String(data: stderrData, encoding: .utf8) ?? ""

                    if process.terminationStatus != 0 {
                        throw APIError.subprocessFailed(process.terminationStatus, stderrStr)
                    }

                    guard let jsonData = stdoutStr.data(using: .utf8),
                          let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
                    else {
                        throw APIError.parseFailed("非 JSON 输出")
                    }

                    if let statusCode = json["status_code"] as? Int, statusCode != 0 {
                        let msg = json["status_msg"] as? String ?? "未知错误"
                        throw APIError.apiError(msg)
                    }

                    let awemeList = json["aweme_list"] as? [[String: Any]] ?? []
                    let hasMore = (json["has_more"] as? Int ?? 0) != 0
                    let nextCursor = json["max_cursor"] as? Int ?? 0

                    return (
                        videos: awemeList.compactMap { parseAweme($0) },
                        hasMore: hasMore,
                        nextCursor: nextCursor
                    )
                }.value
            }

            // 任务 2:超时 watchdog —— 60s 后强 kill Python 进程
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(hardTimeout * 1_000_000_000))
                // 超时:用 pkill 强杀所有 douyin_api.py 进程(都应该是我们的)
                let pkill = Process()
                pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
                pkill.arguments = ["-9", "-f", "douyin_api.py"]
                do { try pkill.run() } catch { /* 忽略 */ }
                pkill.waitUntilExit()
                AppLog.api.warning("fetchPostPage: Python 调用超时(\(Int(hardTimeout))s),已强杀")
                throw APIError.subprocessFailed(
                    -1,
                    "douyin_api.py 调用超时(\(Int(hardTimeout))s),已强制终止"
                )
            }

            // 取第一个完成的任务结果,另一个取消
            guard let result = try await group.next() else {
                throw APIError.apiError("未知错误:子任务都未返回")
            }
            group.cancelAll()
            return result
        }
    }

    // MARK: - 增量分页（"检查更新"用）

    /// 增量获取博主的新视频 —— 早停优化版
    ///
    /// 抖音 API 返回的视频按 publishDate 倒序(最新在前)。本方法三层早停保证秒级返回:
    /// 1. **awemeId 命中**(首选):遍历当前页,遇到 knownAwemeIds 里的 ID 立即停止
    /// 2. **publishDate 兜底**:即使 hitKnown 因数据不一致未触发,视频 publishDate < knownOldestDate
    ///    时也停(用户已知最老的视频就是分界线)
    /// 3. **硬上限**:maxPages=5 (90 个) + 30s 总超时,保证不会拖太久
    ///
    /// 收益:对日常检查更新,通常 page 1 就停(18 个),避免拉全量 800+ 个
    /// - Parameters:
    ///   - knownAwemeIds: 已有视频的 awemeId 集合(早停 1)
    ///   - knownOldestDate: 已知最老视频的发布时间(早停 2,可选)
    ///   - onProgress: 进度回调 (fetched),fetched 是当前已确认"新"的视频数
    /// - Returns: 新视频列表(按 publishDate 倒序)
    static func fetchNewPosts(
        secUid: String,
        knownAwemeIds: Set<String>,
        knownOldestDate: Date? = nil,
        onProgress: (@Sendable (Int) -> Void)? = nil
    ) async throws -> [VideoMeta] {
        var newVideos: [VideoMeta] = []
        var cursor = 0
        var hasMore = true
        var pageCount = 0
        // 硬上限:5 页 = 90 个视频。日常检查 page 1 就停,极端情况也最多 90 个
        let maxPages = 5
        // 总超时:30s 内必须返回,不管 hitKnown 有没有触发
        let totalTimeout: TimeInterval = 30

        let startTime = Date()

        while hasMore && pageCount < maxPages {
            // 总超时检查
            if Date().timeIntervalSince(startTime) > totalTimeout {
                AppLog.api.warning("fetchNewPosts: 达到 30s 总超时,停止分页(已拉到 \(newVideos.count) 个)")
                break
            }

            let (pageVideos, more, nextCursor) = try await fetchPostPage(
                secUid: secUid,
                maxCursor: cursor
            )
            pageCount += 1

            AppLog.api.debug("fetchNewPosts: page \(pageCount) cursor=\(cursor) → \(nextCursor) hasMore=\(more) videos=\(pageVideos.count)")

            if pageVideos.isEmpty {
                break
            }

            // 三层早停 —— 顺序:hitKnown(1) → publishDate(2) → 不停继续
            var shouldStop = false
            var stopReason = ""
            for video in pageVideos {
                // 早停 1:命中已知 awemeId
                if knownAwemeIds.contains(video.awemeId) {
                    shouldStop = true
                    stopReason = "命中已知视频"
                    break
                }
                // 早停 2:视频比已知最老的还老 —— 抖音按时间倒序,过了分界线就停
                if let oldest = knownOldestDate,
                   let pubDate = video.publishDate,
                   pubDate < oldest {
                    shouldStop = true
                    stopReason = "已过最早已知日期"
                    break
                }
                newVideos.append(video)
            }

            onProgress?(newVideos.count)

            if shouldStop {
                AppLog.api.info("fetchNewPosts: page \(pageCount) \(stopReason),停止 · 共 \(newVideos.count) 个新视频")
                break
            }

            // 早停 3:cursor 没推进(API 异常,极少见)
            if nextCursor <= cursor {
                AppLog.api.warning("fetchNewPosts: cursor 未推进 (\(cursor) → \(nextCursor)),停止")
                break
            }

            cursor = nextCursor
            hasMore = more
        }

        return newVideos
    }

    // MARK: - JSON 解析

    /// 将 API 返回的 aweme 对象转为 VideoMeta
    private static func parseAweme(_ aweme: [String: Any]) -> VideoMeta? {
        // aweme_id: 抖音返回字符串类型，如 "7340267502204652834"
        guard let awemeId = aweme["aweme_id"] as? String ?? (aweme["aweme_id"] as? Int).map({ "\($0)" }),
              !awemeId.isEmpty
        else { return nil }

        // desc
        let title = aweme["desc"] as? String ?? "无标题"

        // duration: 抖音 API 返回毫秒，VideoMeta.duration 存秒
        let durationMs: Int
        if let video = aweme["video"] as? [String: Any],
           let dur = video["duration"] as? Int {
            durationMs = dur
        } else {
            durationMs = aweme["duration"] as? Int ?? 0
        }
        let duration = durationMs / 1000

        // cover
        let coverURL: String? = {
            if let video = aweme["video"] as? [String: Any],
               let cover = video["cover"] as? [String: Any],
               let urlList = cover["url_list"] as? [String],
               let first = urlList.first { return first }
            if let covers = aweme["cover"] as? [[String: Any]],
               let urlList = covers.first?["url_list"] as? [String],
               let first = urlList.first { return first }
            return nil
        }()

        // publish date
        let publishDate: Date? = {
            if let ts = aweme["create_time"] as? Int {
                return Date(timeIntervalSince1970: TimeInterval(ts))
            }
            return nil
        }()

        // author:抖音 aweme 顶层必有 author 字段,直接提取省掉额外 API 调用
        let author = aweme["author"] as? [String: Any]
        let authorNickname = author?["nickname"] as? String
        let authorAvatarURL: String? = {
            if let thumb = author?["avatar_thumb"] as? [String: Any],
               let urlList = thumb["url_list"] as? [String],
               let first = urlList.first { return first }
            return nil
        }()

        // statistics
        let stats = aweme["statistics"] as? [String: Any]
        let diggCount = stats?["digg_count"] as? Int ?? 0
        let commentCount = stats?["comment_count"] as? Int ?? 0
        let shareCount = stats?["share_count"] as? Int ?? 0
        let collectCount = stats?["collect_count"] as? Int ?? 0

        return VideoMeta(
            awemeId: awemeId,
            title: title,
            duration: duration,
            coverURL: coverURL,
            publishDate: publishDate,
            diggCount: diggCount,
            commentCount: commentCount,
            shareCount: shareCount,
            collectCount: collectCount,
            authorNickname: authorNickname,
            authorAvatarURL: authorAvatarURL
        )
    }
}
