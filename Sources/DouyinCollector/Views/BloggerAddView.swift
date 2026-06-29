import SwiftUI
import SwiftData

/// 添加视频弹窗 v3 —— 网易云 / 抖音风格
/// ─────────────────────────────────────────────────
/// 设计语言:DS.* token + 品牌粉红主操作按钮
///
/// 支持两种输入:
/// 1. 视频链接(任意抖音视频 URL) → 解析视频 → 创建/复用博主 → 拉取博主全部视频列表
/// 2. 博主主页链接(https://www.douyin.com/user/<secUid>) → 直接拉取全部视频列表
struct BloggerAddView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var inputURL: String = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var progressMessage: String?  // 批量拉取进度文字
    @State private var progressFraction: Double?  // 进度条 0~1

    var targetBlogger: Blogger?

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            // 顶部标题
            HStack(spacing: DS.Spacing.s) {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.s)
                        .fill(DS.Palette.brandPink.opacity(0.12))
                        .frame(width: 32, height: 32)
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DS.Palette.brandPink)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("添加博主")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("粘贴视频链接或博主主页链接，自动拉取全部视频")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }

            // 输入区
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                Text("视频链接")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
                    .textCase(.uppercase)

                HStack(alignment: .top, spacing: DS.Spacing.s) {
                    TextField("https://www.douyin.com/user/<ID> 或视频链接", text: $inputURL, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .monospaced))
                        .padding(.horizontal, DS.Spacing.s + 2)
                        .padding(.vertical, DS.Spacing.s + 2)
                        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.s))
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.s)
                                .stroke(DS.Palette.separator.opacity(0.5), lineWidth: 0.5)
                        )
                        .lineLimit(1...3)
                        .disabled(isWorking)
                        .onSubmit { Task { await add() } }

                    Button {
                        if let clip = NSPasteboard.general.string(forType: .string) {
                            inputURL = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DS.Palette.brandPink)
                            .frame(width: 36, height: 36)
                            .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.s))
                    }
                    .buttonStyle(.plain)
                    .help("从剪贴板粘贴")
                    .disabled(isWorking)
                }

                Text("支持视频链接或博主主页链接 (douyin.com/user/<ID>)，自动拉取博主全部视频列表。")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
            }

            // Cookie 警告
            if CookieManager.currentMode() == .none {
                HStack(spacing: DS.Spacing.s) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DS.Palette.statusWarning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("尚未配置 cookie，抖音要求登录后才能拉取视频。")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.Palette.statusWarning)
                        Button("打开设置 → 账号 → 导入 Cookie") {
                            dismiss()
                            // 通过 AppState 打开设置页
                            NotificationCenter.default.post(name: .openCookieSettings, object: nil)
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.brandPink)
                    }
                    Spacer()
                }
                .padding(.horizontal, DS.Spacing.s + 2)
                .padding(.vertical, DS.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.statusWarning.opacity(0.10), in: .rect(cornerRadius: DS.Radius.s))
            }

            // 错误消息
            if let error = errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.brandPink)
                    .textSelection(.enabled)
                    .padding(.horizontal, DS.Spacing.s + 2)
                    .padding(.vertical, DS.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Palette.brandPink.opacity(0.08), in: .rect(cornerRadius: DS.Radius.s))
            }

            // 进度
            if isWorking {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(spacing: DS.Spacing.s) {
                        ProgressView().controlSize(.small)
                        Text(progressMessage ?? "正在处理…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DS.Palette.brandPink)
                        Spacer()
                    }
                    // 有总数时显示确定进度条，否则显示不定进度条
                    if let fraction = progressFraction, fraction > 0 {
                        ProgressView(value: min(fraction, 1.0), total: 1.0)
                            .tint(DS.Palette.brandPink)
                    } else {
                        ProgressView()
                            .tint(DS.Palette.brandPink)
                            .scaleEffect(x: 1, y: 0.5, anchor: .center)
                    }
                }
            }

            Spacer(minLength: 0)

            // 底部按钮
            HStack(spacing: DS.Spacing.s) {
                Button("取消") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.s)
                    .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.m))
                    .keyboardShortcut(.cancelAction)
                    .disabled(isWorking)

                Spacer()

                Button {
                    Task { await add() }
                } label: {
                    Label("添加", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.l)
                        .padding(.vertical, DS.Spacing.s)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m)
                        .fill(DS.Palette.brandPink)
                )
                .keyboardShortcut(.defaultAction)
                .disabled(inputURL.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
            }
        }
        .padding(DS.Spacing.l)
        .frame(width: 520)
        .background(DS.Palette.bgWindow)
    }

    private func add() async {
        let url = inputURL.trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty else { return }

        isWorking = true
        errorMessage = nil
        progressMessage = nil
        progressFraction = nil
        defer { isWorking = false }

        do {
            // ── 解析短链接（v.douyin.com）→ 拿到最终目标 URL ──
        let resolvedURL: String
        if url.contains("v.douyin.com") {
            progressMessage = "正在解析短链接…"
            if let resolved = await resolveShortURL(url) {
                resolvedURL = resolved
                progressMessage = nil
            } else {
                // 解析失败，回退到直接用原 URL
                resolvedURL = url
            }
        } else {
            resolvedURL = url
        }

        // ── 判断输入类型 ──
        if resolvedURL.contains("/share/user/") || resolvedURL.contains("/user/") {
            // 博主主页链接或分享链接：提取 secUid → 直接拉取全部视频列表
            try await addByHomepage(resolvedURL)
        } else {
            // 视频链接：先解析单视频，再拉取全部视频列表
            try await addByVideo(resolvedURL)
        }
        } catch {
            errorMessage = error.localizedDescription
            AppLog.ui.error("添加失败：\(error.localizedDescription)")
        }
    }

    /// 通过视频链接添加：解析视频 → 创建/复用博主 → 拉取全部视频列表
    private func addByVideo(_ url: String) async throws {
        progressMessage = "正在解析视频…"
        let info = try await YTDLPService.shared.fetchVideoInfo(url: url)

        let allBloggers = (try? modelContext.fetch(FetchDescriptor<Blogger>())) ?? []
        let blogger: Blogger
        if let existing = allBloggers.first(where: { $0.secUid == info.secUid }) {
            blogger = existing
        } else {
            blogger = Blogger(
                secUid: info.secUid,
                nickname: info.nickname,
                avatarURL: info.avatarURL,
                videoCount: 1
            )
            modelContext.insert(blogger)
            AppLog.ui.info("创建新博主：\(info.nickname) (secUid=\(info.secUid.prefix(20))…)")
        }

        // 添加该单视频
        let awemeId = info.meta.awemeId
        let videoDescriptor = FetchDescriptor<Video>(
            predicate: #Predicate { $0.awemeId == awemeId }
        )
        if (try? modelContext.fetch(videoDescriptor).first) == nil {
            await VideoSync.sync(blogger: blogger, metas: [info.meta], context: modelContext)
        }

        // 拉取博主全部视频列表
        try await fetchAllVideos(for: blogger)
        // fetchAllVideos 完成后 dismiss，这里加个兜底
        if isWorking { dismiss() }
    }

    /// 通过博主主页链接添加：提取 secUid → 拉取视频 → 从第一个视频提取博主信息
    private func addByHomepage(_ url: String) async throws {
        // 从 URL 提取 secUid: https://www.douyin.com/user/<secUid>
        guard let secUid = extractSecUid(from: url) else {
            throw AddError.invalidHomepageURL
        }

        progressMessage = "正在获取博主视频列表…"

        // 检查博主是否已存在
        let allBloggers = (try? modelContext.fetch(FetchDescriptor<Blogger>())) ?? []
        if let existing = allBloggers.first(where: { $0.secUid == secUid }) {
            try await fetchAllVideos(for: existing)
            return
        }

        // 新博主：先获取视频列表，用第一条视频的作者信息创建 Blogger
        let videos = try await DouyinAPIService.fetchPostList(secUid: secUid) { done, total in
            Task { @MainActor in
                let displayTotal = total > 0 ? total : max(done + 18, 36)
                progressMessage = "正在获取视频列表…(\(done))"
                progressFraction = Double(done) / Double(displayTotal)
            }
        }

        guard let firstVideo = videos.first else {
            throw AddError.noVideos
        }

        // 博主信息:直接用第一个视频的 author 字段(已在 fetchPostList 中 parseAweme 提取到),
        // 无需再额外发 count=1 的 API 请求 —— 省掉一次 Python 子进程 + 风控风险。
        let bloggerNickname = firstVideo.authorNickname ?? "博主_\(secUid.prefix(10))"
        let bloggerAvatar = firstVideo.authorAvatarURL ?? firstVideo.coverURL

        let blogger = Blogger(
            secUid: secUid,
            nickname: bloggerNickname,
            avatarURL: bloggerAvatar,
            videoCount: videos.count
        )
        modelContext.insert(blogger)
        AppLog.ui.info("创建新博主（主页链接）：\(bloggerNickname)")

        // 批量入库
        progressMessage = "正在导入视频…(0/\(videos.count))"
        for i in stride(from: 0, to: videos.count, by: 20) {
            let end = min(i + 20, videos.count)
            let batchMetas = Array(videos[i..<end])
            await VideoSync.sync(blogger: blogger, metas: batchMetas, context: modelContext)
            progressMessage = "正在导入视频…(\(end)/\(videos.count))"
        }

        blogger.videoCount = videos.count
        blogger.lastFetchedAt = .now
        try modelContext.save()
        AppLog.ui.info("添加博主成功：\(bloggerNickname) · \(videos.count) 个视频")
        dismiss()
    }

    /// 拉取博主全部视频列表并入库
    private func fetchAllVideos(for blogger: Blogger) async throws {
        let secUid = blogger.secUid
        progressMessage = "正在获取博主视频列表…"

        let newVideos = try await DouyinAPIService.fetchPostList(secUid: secUid) { done, total in
            Task { @MainActor in
                let displayTotal = total > 0 ? total : max(done + 18, 36)  // 估算
                progressMessage = "正在获取视频列表…(\(done))"
                progressFraction = Double(done) / Double(displayTotal)
            }
        }

        guard !newVideos.isEmpty else {
            blogger.lastFetchedAt = .now
            try modelContext.save()
            AppLog.ui.info("博主 \(blogger.nickname) 暂无视频")
            dismiss()
            return
        }

        progressMessage = "正在导入视频…(0/\(newVideos.count))"
        // 分批入库，每批 20 个
        for i in stride(from: 0, to: newVideos.count, by: 20) {
            let end = min(i + 20, newVideos.count)
            let batch = Array(newVideos[i..<end])
            await VideoSync.sync(blogger: blogger, metas: batch, context: modelContext)
            progressMessage = "正在导入视频…(\(end)/\(newVideos.count))"
        }

        blogger.videoCount = newVideos.count
        blogger.lastFetchedAt = .now
        try modelContext.save()

        AppLog.ui.info("批量入库完成：\(blogger.nickname) · \(newVideos.count) 个视频")
        dismiss()
    }

    /// 解析 v.douyin.com 短链接 → 获取重定向后的最终 URL
    /// ⚠️ 用 RedirectBlocker 阻止 URLSession 自动跟随重定向
    private func resolveShortURL(_ url: String) async -> String? {
        guard let reqURL = URL(string: url) else { return nil }
        var request = URLRequest(url: reqURL)
        request.httpMethod = "GET"
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        let delegate = RedirectBlocker()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        do {
            let (_, response) = try await session.data(for: request, delegate: delegate)
            if let httpResp = response as? HTTPURLResponse,
               (300...399).contains(httpResp.statusCode),
               let location = httpResp.value(forHTTPHeaderField: "Location"),
               !location.isEmpty {
                AppLog.ui.info("短链接解析: \(url) → \(location)")
                return location
            }
        } catch {
            AppLog.ui.warning("短链接解析失败: \(error)")
        }
        return nil
    }

    /// 从抖音 URL 提取 secUid（支持多种格式）
    private func extractSecUid(from url: String) -> String? {
        // 支持的格式:
        //   https://www.douyin.com/user/<secUid>
        //   https://www.iesdouyin.com/share/user/<secUid>?...
        let patterns = [
            "douyin.com/user/",
            "iesdouyin.com/share/user/",
        ]
        for pattern in patterns {
            if let range = url.range(of: pattern) {
                var rest = String(url[range.upperBound...])
                if let qIdx = rest.firstIndex(of: "?") { rest = String(rest[..<qIdx]) }
                if let hIdx = rest.firstIndex(of: "#") { rest = String(rest[..<hIdx]) }
                rest = rest.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if rest.hasPrefix("MS4w") && rest.count > 20 {
                    return rest
                }
            }
        }
        return nil
    }

    enum AddError: LocalizedError {
        case invalidHomepageURL
        case noVideos

        var errorDescription: String? {
            switch self {
            case .invalidHomepageURL:
                return "无法从链接中提取博主 ID，请使用 https://www.douyin.com/user/<ID> 格式"
            case .noVideos:
                return "该博主暂无视频"
            }
        }
    }
}

/// URLSession 代理：阻止自动跟随 3xx 重定向，使我们能拿到原始 302 Location header
final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        return nil  // 不跟随重定向
    }
}
