import SwiftUI
import SwiftData

/// AppState：跨视图共享状态（设置页开关、环境状态等）
@MainActor
@Observable
final class AppState {
    /// 当前是否显示设置页 —— 由导航栈派生,不再手动维护,避免与 navStack 不同步
    var showSettings: Bool { navStack.last == .settings }
    var showFirstRunGuide: Bool = false
    var envStatus: EnvironmentChecker.Status

    /// 用户消息提示（菜单操作结果反馈）
    var bannerMessage: String?

    /// 刷新进度（"检查更新"/"刷新元数据" 等长任务用）—— 锚定进度条 UI
    /// 与 BloggerAddView 内的进度 UI 风格一致（粉色 spinner + 文字 + 进度条）
    struct RefreshProgress {
        var isActive: Bool = false
        var message: String = ""
        var fraction: Double? = nil       // nil = 不定进度（spinner only）
        var bloggerName: String = ""
    }
    var refreshProgress = RefreshProgress()

    /// 当前主题(换肤)。初值从 ThemeRuntime 取(后者读 UserDefaults),保证视图首次渲染前已就位
    var theme: AppTheme = ThemeRuntime.shared.current

    // MARK: - 导航历史栈
    // 浏览器式"上一页"语义。栈底 = 主区,栈空 = 在主区(根)。
    // 任何"进入子页面"动作 push 一条,点 ← 永远 pop 直到栈空。
    // 放在 AppState 让 ⌘, 也能入栈(命令在 App 层注册,ContentView 拿不到)。
    enum NavEntry: Hashable {
        case blogger(secUid: String)
        case settings
        case globalAll          // 全部视频(跨博主,按日期倒序)
        case globalDownloaded   // 已下载(跨博主)
        case globalTranscribed  // 已转写(跨博主)
    }
    var navStack: [NavEntry] = []
    /// 返回按钮是否可点 = 栈非空
    var canGoBack: Bool { !navStack.isEmpty }

    /// 侧栏当前选中的是哪个条目(由 navStack 顶部派生)
    enum SidebarSelection: Hashable {
        case globalAll
        case globalDownloaded
        case globalTranscribed
        case blogger(Blogger)
    }

    init() {
        self.envStatus = EnvironmentChecker.check()
        // 首次启动：检测到环境不完整时显示引导
        if !envStatus.allReady {
            self.showFirstRunGuide = true
        }
    }

    func refreshEnv() {
        envStatus = EnvironmentChecker.check()
    }

    // MARK: - 导航

    /// 打开设置页(去重:已在 settings 不重复 push)
    func openSettings() {
        if case .settings = navStack.last { return }
        navStack.append(.settings)
    }

    /// 导航到全局视图(去重:同类型不重复 push)
    func navigateToGlobal(_ entry: NavEntry) {
        if navStack.last == entry { return }
        navStack.append(entry)
    }

    /// 侧栏选博主:推入栈(去重同博主重复点击)
    func navigate(toBlogger secUid: String, fromSettings: Bool = false) {
        // 从设置页选博主:保留设置页在栈里,博主推在上面,← 返回可回到设置页
        if fromSettings {
            refreshEnv()
        }
        // 去重:栈顶是同博主不重复 push
        if case .blogger(let topUid) = navStack.last, topUid == secUid { return }
        navStack.append(.blogger(secUid: secUid))
    }

    /// 点 ← 弹栈:把"目标 entry"(弹栈后的栈顶,即"上一页")交给视图层去 apply。
    /// 返回的 entry 代表"现在该显示的页面":
    ///   - nil:栈已空,落到主区(根)
    ///   - .blogger(uid):显示该博主
    ///   - .settings:显示设置页
    ///
    /// 注意:之前实现返回的是被弹掉的那一条(也就是"上一页刚离开的页面"),
    /// ContentView 把它当目标 → 从设置/博主页返回时永远走不掉。改成返回"弹栈后的栈顶",
    /// 才是真正的"上一页"。
    func popToPreviousEntry() -> NavEntry? {
        guard !navStack.isEmpty else { return nil }
        navStack.removeLast()
        return navStack.last
    }

    /// 切换主题:
    /// 1) 先改 self.theme —— @Observable 触发 SwiftUI 重渲染
    /// 2) 同步 ThemeRuntime —— 落盘 + 通知 AppKit 部分(VideoCardItem)
    func setTheme(_ theme: AppTheme) {
        self.theme = theme
        ThemeRuntime.shared.set(theme)
    }

    /// 把所有 transcriptStatus == "running" 的视频重置为 idle（菜单/启动都调）
    /// 同时把 markdownStatus == "running" 也重置为 none(进程崩了不会自己恢复)
    /// - Parameter container: SwiftData 容器
    /// - Returns: 被重置的视频数量(只算转写)
    @discardableResult
    func reapStaleTranscripts(in container: ModelContainer) -> Int {
        AppLog.whisper.info("reapStaleTranscripts: 启动清理")
        let context = ModelContext(container)
        // 不带 predicate 先全量 fetch，避免 predicate 编译失败导致 fetch 抛错
        let allDescriptor = FetchDescriptor<Video>()
        do {
            let all = try context.fetch(allDescriptor)
            AppLog.whisper.info("reapStaleTranscripts: 全量 fetch 到 \(all.count) 条")
            let staleTranscript = all.filter { $0.transcriptStatus == .running }
            let staleMarkdown = all.filter { $0.markdownStatus == .running }
            AppLog.whisper.info("reapStaleTranscripts: 转写 running \(staleTranscript.count) 条,MD running \(staleMarkdown.count) 条")
            for video in staleTranscript {
                AppLog.whisper.info("reapStaleTranscripts: 重置转写 \(video.awemeId)")
                video.transcriptStatus = .idle
                video.transcriptStage = .extract
                video.transcriptProgress = 0
            }
            for video in staleMarkdown {
                AppLog.whisper.info("reapStaleTranscripts: 重置 MD \(video.awemeId)")
                video.markdownStatus = .none
                video.markdownStage = .call
                video.markdownProgress = 0
            }
            try context.save()
            let total = staleTranscript.count + staleMarkdown.count
            if total > 0 {
                bannerMessage = "已重置 \(total) 条卡死的任务(转写 \(staleTranscript.count) · MD \(staleMarkdown.count))"
            } else {
                bannerMessage = "没有卡死的转写任务"
            }
            return staleTranscript.count
        } catch {
            AppLog.whisper.error("清理卡死任务失败：\(error)")
            bannerMessage = "清理失败：\(error.localizedDescription)"
            return 0
        }
    }

    /// 批量刷新某个博主名下所有视频的元数据，进度通过 bannerMessage 反馈
    func refreshAllMetadata(
        for blogger: Blogger,
        context: ModelContext
    ) async {
        bannerMessage = "开始刷新「\(blogger.nickname)」的所有视频…"
        do {
            let result = try await VideoSync.refreshAllMetadata(in: blogger, context: context) { [weak self] done, total in
                Task { @MainActor [weak self] in
                    self?.bannerMessage = "正在刷新 \(done)/\(total)…"
                }
            }
            bannerMessage = "「\(blogger.nickname)」已刷新 \(result.succeeded) 条，失败 \(result.failed) 条"
        } catch {
            AppLog.whisper.error("批量刷新失败：\(error)")
            bannerMessage = "批量刷新失败：\(error.localizedDescription)"
        }
    }

    /// 检查博主是否有新视频（增量更新）
    /// - Parameter forceFull: true = 忽略已有最新视频日期,重新拉全量后按 awemeId 去重入库
    ///                     (用于修复"以前只拉到部分视频"的场景)
    func refreshBloggerVideos(
        for blogger: Blogger,
        context: ModelContext,
        forceFull: Bool = false
    ) async {
        let name = blogger.nickname
        refreshProgress = RefreshProgress(
            isActive: true,
            message: forceFull
                ? "正在重新拉取「\(name)」的全量视频…"
                : "正在检查「\(name)」的新视频…",
            fraction: nil,
            bloggerName: name
        )
        defer {
            // 完成后保留 2s 再淡出,让用户看到最终状态
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if refreshProgress.bloggerName == name {
                    refreshProgress = RefreshProgress()
                }
            }
        }
        do {
            // 找到博主已有视频 + 收集 awemeId 集合(用于早停判断)
            let targetSecUid = blogger.secUid
            let descriptor = FetchDescriptor<Video>(
                predicate: #Predicate { $0.blogger?.secUid == targetSecUid },
                sortBy: [SortDescriptor(\.publishDate, order: .forward)]  // 升序,first 就是最老
            )
            let existingVideos = (try? context.fetch(descriptor)) ?? []
            let knownAwemeIds = Set(existingVideos.map { $0.awemeId })
            let knownOldestDate = existingVideos.first?.publishDate  // 已知最老视频时间(早停 2 用)
            let hasExisting = !knownAwemeIds.isEmpty

            // 拉取新视频
            // - forceFull: 走 --all 全量(用于补齐缺失视频)
            // - 增量 + 有已知: 分页 + 早停(命中已知 awemeId 或 publishDate 兜底)—— 大博主日常检查秒级完成
            // - 首次(无已知): 走全量
            let newVideos: [VideoMeta]
            if forceFull {
                let allVideos = try await DouyinAPIService.fetchPostList(
                    secUid: blogger.secUid
                ) { [weak self] done, total in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let frac = total > 0 ? Double(done) / Double(total) : nil
                        self.refreshProgress.message = "正在获取视频列表…(\(done)/\(total))"
                        self.refreshProgress.fraction = frac
                    }
                }

                // forceFull 模式下顺便同步博主昵称/头像
                if let firstMeta = allVideos.first,
                   let newNickname = firstMeta.authorNickname,
                   !newNickname.isEmpty,
                   newNickname != blogger.nickname {
                    AppLog.ui.info("更新博主昵称：\(blogger.nickname) → \(newNickname)")
                    blogger.nickname = newNickname
                }
                if let firstMeta = allVideos.first,
                   let newAvatar = firstMeta.authorAvatarURL,
                   !newAvatar.isEmpty,
                   newAvatar != blogger.avatarURL {
                    blogger.avatarURL = newAvatar
                }

                // 全量交给 sync —— VideoSync.sync 按 awemeId 去重
                newVideos = allVideos
            } else if hasExisting {
                // 增量:分页 + 三层早停保证秒级返回
                newVideos = try await DouyinAPIService.fetchNewPosts(
                    secUid: blogger.secUid,
                    knownAwemeIds: knownAwemeIds,
                    knownOldestDate: knownOldestDate
                ) { [weak self] count in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.refreshProgress.message = "正在拉取新视频…(已找到 \(count) 个)"
                    }
                }
            } else {
                // 首次刷新(无任何已知视频):走全量
                let allVideos = try await DouyinAPIService.fetchPostList(
                    secUid: blogger.secUid
                ) { [weak self] done, total in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let frac = total > 0 ? Double(done) / Double(total) : nil
                        self.refreshProgress.message = "正在获取视频列表…(\(done)/\(total))"
                        self.refreshProgress.fraction = frac
                    }
                }
                newVideos = allVideos
            }

            if newVideos.isEmpty {
                refreshProgress.message = "「\(blogger.nickname)」暂无新视频"
                refreshProgress.fraction = 1.0
                blogger.lastFetchedAt = .now
                try context.save()
                return
            }

            // 批量入库
            refreshProgress.message = "发现 \(newVideos.count) 个新视频，正在导入…"
            for i in stride(from: 0, to: newVideos.count, by: 20) {
                let end = min(i + 20, newVideos.count)
                let batch = Array(newVideos[i..<end])
                await VideoSync.sync(blogger: blogger, metas: batch, context: context)
                refreshProgress.message = "正在导入新视频…(\(end)/\(newVideos.count))"
                refreshProgress.fraction = Double(end) / Double(newVideos.count)
            }

            blogger.lastFetchedAt = .now
            try context.save()
            if forceFull {
                refreshProgress.message = "✓「\(blogger.nickname)」全量同步完成 · 共 \(newVideos.count) 个视频"
                AppLog.ui.info("全量同步完成：\(blogger.nickname) · \(newVideos.count) 个视频")
            } else {
                refreshProgress.message = "✓「\(blogger.nickname)」发现 \(newVideos.count) 个新视频"
                AppLog.ui.info("增量更新完成：\(blogger.nickname) · +\(newVideos.count) 个新视频")
            }
            refreshProgress.fraction = 1.0
        } catch {
            AppLog.ui.error("检查更新失败：\(error)")
            refreshProgress.message = "检查更新失败：\(error.localizedDescription)"
            refreshProgress.fraction = nil
        }
    }
}

/// 首次启动引导(网易云 / 抖音风格)
struct FirstRunGuideView: View {
    @Bindable var state: AppState

    var body: some View {
        // 设置页与首次引导平级:showSettings 为 true 时整页切到 SettingsPage,
        // SettingsPage.close() 会在退出时 refreshEnv(),用户回到引导页时已是最新状态。
        Group {
            if state.showSettings {
                SettingsPage()
            } else {
                guideBody
            }
        }
        .animation(DS.Motion.normal, value: state.showSettings)
    }

    private var guideBody: some View {
        ZStack {
            DS.Palette.bgWindow.ignoresSafeArea()

            VStack(spacing: DS.Spacing.xl) {
                // 顶部品牌红头(和主界面一致)
                TopBrandHeader(
                    searchText: .constant(""),
                    onAdd: {},
                    onSettings: { state.openSettings() }
                )

                Spacer()

                heroIcon

                VStack(spacing: DS.Spacing.s) {
                    Text("欢迎使用 DouyinCollector")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)

                    Text("首次使用需要准备以下环境")
                        .font(.system(size: 13))
                        .foregroundStyle(DS.Palette.textSecondary)
                }

                // 步骤列表
                VStack(spacing: DS.Spacing.s) {
                    GuideRow(
                        number: "1",
                        title: "yt-dlp",
                        done: state.envStatus.ytDlpAvailable,
                        detail: "自动下载或手动 curl 安装"
                    )
                    GuideRow(
                        number: "2",
                        title: "ffmpeg",
                        done: state.envStatus.ffmpegAvailable,
                        detail: "运行 brew install ffmpeg"
                    )
                    GuideRow(
                        number: "3",
                        title: "whisper.cpp",
                        done: state.envStatus.whisperBinaryAvailable,
                        detail: "brew install whisper-cpp"
                    )
                    GuideRow(
                        number: "4",
                        title: "Whisper 模型",
                        done: state.envStatus.modelAvailable,
                        detail: "1.5GB,首次使用在线下载"
                    )
                }
                .padding(DS.Spacing.l)
                .frame(maxWidth: 480)
                .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.l))

                HStack(spacing: DS.Spacing.s) {
                    Button("退出") {
                        NSApplication.shared.terminate(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.s)
                    .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.m))

                    Button {
                        state.refreshEnv()
                    } label: {
                        Label("刷新状态", systemImage: "arrow.clockwise")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DS.Palette.textPrimary)
                            .padding(.horizontal, DS.Spacing.m)
                            .padding(.vertical, DS.Spacing.s)
                    }
                    .buttonStyle(.plain)
                    .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.m))

                    Button {
                        state.openSettings()
                    } label: {
                        Label("打开设置", systemImage: "gearshape")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, DS.Spacing.m)
                            .padding(.vertical, DS.Spacing.s)
                    }
                    .buttonStyle(.plain)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.m)
                            .fill(DS.Palette.brandPink)
                    )
                    .disabled(state.envStatus.allReady)
                }

                Spacer()
            }
        }
    }

    private var heroIcon: some View {
        ZStack {
            Circle()
                .stroke(DS.Palette.brandCyan.opacity(0.4), lineWidth: 2)
                .frame(width: 120, height: 120)

            Circle()
                .fill(DS.Palette.brandPink.opacity(0.10))
                .frame(width: 96, height: 96)

            Circle()
                .fill(DS.Palette.brandCyan.opacity(0.20))
                .frame(width: 68, height: 68)

            Image(systemName: "wand.and.stars")
                .font(.system(size: 36))
                .foregroundStyle(DS.Palette.brandPink)
        }
    }
}

private struct GuideRow: View {
    let number: String
    let title: String
    let done: Bool
    let detail: String

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            // 编号 / 完成状态圆
            ZStack {
                Circle()
                    .fill(done ? DS.Palette.statusSuccess : DS.Palette.brandPink)
                    .frame(width: 28, height: 28)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text(number)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer()

            // 状态标签
            Text(done ? "✓ 就绪" : "待安装")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(done ? DS.Palette.statusSuccess : DS.Palette.brandPink)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    (done ? DS.Palette.statusSuccess : DS.Palette.brandPink).opacity(0.10),
                    in: .rect(cornerRadius: 4)
                )
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
    }
}