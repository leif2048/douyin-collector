import SwiftUI
import SwiftData

/// 中间视频列表
struct VideoListView: View {
    let blogger: Blogger
    @Binding var focusedVideo: Video?
    @Binding var selectedVideoIDs: Set<String>
    var searchText: String = ""

    @Environment(\.modelContext) private var modelContext
    @State private var allVideos: [Video] = []
    @State private var filter: Filter = .all
    @State private var showAddSheet = false
    /// 勾选模式:true = 点击卡片 toggle 选中;false = 点击卡片仅打开详情
    @State private var selectionMode: Bool = false
    /// 单视频删除确认 —— 非 nil 时弹确认对话框
    @State private var pendingDeleteVideo: Video?
    /// 批量删除确认 —— true 时弹确认对话框
    @State private var showBatchDeleteConfirm: Bool = false

    private let bloggerSecUid: String

    enum Filter: String, CaseIterable, Identifiable {
        case all = "全部"
        case downloaded = "已下载"
        case transcribed = "已转写"
        case pending = "待下载"
        var id: String { rawValue }
    }

    init(blogger: Blogger,
         focusedVideo: Binding<Video?>,
         selectedVideoIDs: Binding<Set<String>>,
         searchText: String = "") {
        self.blogger = blogger
        self._focusedVideo = focusedVideo
        self._selectedVideoIDs = selectedVideoIDs
        self.searchText = searchText
        self.bloggerSecUid = blogger.secUid
    }

    /// 每次渲染时手动 fetch（避免 #Predicate 捕获变量的兼容性坑）
    /// 注意:每次访问都会触发一次 fetch。body 内通过 let 一次性计算并复用结果。
    private var videos: [Video] {
        let secUid = bloggerSecUid
        let descriptor = FetchDescriptor<Video>(
            predicate: #Predicate<Video> { video in
                video.blogger?.secUid == secUid
            },
            sortBy: [SortDescriptor(\.publishDate, order: .reverse)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    /// 纯函数,接收预取的 allVideos,避免每次访问都重新 fetch
    func filteredVideos(using allVideos: [Video]) -> [Video] {
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        return allVideos.filter { v in
            // 1. 搜索过滤
            if !trimmed.isEmpty, !v.title.localizedCaseInsensitiveContains(trimmed) {
                return false
            }
            // 2. 筛选器
            switch filter {
            case .all: return true
            case .downloaded: return v.isDownloaded
            case .transcribed: return v.isTranscribed
            case .pending: return !v.isDownloaded
            }
        }
    }

    /// 保留 var filteredVideos 以兼容旧的 context menu(用 lazy 一次性 fetch)
    var filteredVideos: [Video] {
        filteredVideos(using: videos)
    }

    var body: some View {
        // 性能优化:整个 body 内只 fetch 一次,复用结果
        let allVideos = videos
        let filtered = filteredVideos(using: allVideos)

        VStack(spacing: 0) {
            // 顶部筛选条 —— 博主名 + 操作菜单 + 筛选 + 数量
            HStack(spacing: DS.Spacing.s) {
                // 博主名(标题) —— 头像跟侧栏一致,seed 传昵称
                HStack(spacing: DS.Spacing.s) {
                    AvatarView(url: blogger.avatarURL, size: 22, seed: blogger.nickname)
                    Text(blogger.nickname)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                }

                // 批量操作菜单(常驻 / 始终可见,不被详情卡片遮挡)
                batchActionsMenu

                Spacer()

                Picker("筛选", selection: $filter) {
                    ForEach(Filter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360)

                Spacer()

                Text("\(filtered.count) 条")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .padding(.horizontal, DS.Spacing.l)
            .padding(.vertical, DS.Spacing.s)
            .background(DS.Palette.bgWindow)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(DS.Palette.separator.opacity(0.4))
                    .frame(height: 0.5)
            }

            // 勾选模式下:显示提示条(数量 + 退出按钮)
            if selectionMode {
                selectionInfoBar
            }

            if filtered.isEmpty {
                EmptyVideoState(filter: filter, onAdd: { showAddSheet = true })
            } else {
                // 自绘 NSCollectionView(网易云 / 抖音方案)—— 完全脱离 SwiftUI 重渲
                VideoGridView(
                    videos: filtered,
                    selectedVideoIDs: $selectedVideoIDs,
                    selectionMode: selectionMode,
                    onItemClick: { video in
                        // 普通模式:切到该视频 → 由 ContentView 处理"开 / 关切换"
                        focusedVideo = video
                    },
                    onEmptyClick: {
                        // 点空白 → 取消焦点(关闭详情面板)
                        focusedVideo = nil
                    },
                    onItemContextAction: { [self] video, action in
                        // 右键菜单触发 —— 接住后转给对应 confirmationDialog / 异步任务
                        switch action {
                        case .refresh:
                            Task { await refreshMetadata(for: video) }
                        case .delete:
                            pendingDeleteVideo = video
                        }
                    }
                )
                .background(DS.Palette.bgWindow)
            }
        }
        .animation(DS.Motion.fast, value: selectionMode)
        .sheet(isPresented: $showAddSheet) {
            // 复用同一个添加弹窗:预填博主上下文(目前实现里 targetBlogger 暂未使用,
            // 弹窗会根据视频 JSON 自动识别 sec_uid 并复用已有博主)
            BloggerAddView(targetBlogger: blogger)
        }
        // 单视频删除确认
        .confirmationDialog(
            pendingDeleteVideo.map { "确定要删除「\($0.title)」?" } ?? "",
            isPresented: Binding(
                get: { pendingDeleteVideo != nil },
                set: { if !$0 { pendingDeleteVideo = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let v = pendingDeleteVideo {
                Button("删除该视频记录", role: .destructive) {
                    performDeleteVideo(v)
                }
                Button("取消", role: .cancel) {
                    pendingDeleteVideo = nil
                }
            }
        } message: {
            Text("此操作会从数据库中移除该视频的记录。已下载的视频文件保留在本地。")
        }
        // 批量删除确认(勾选模式)
        .confirmationDialog(
            "确定要删除选中的 \(selectedVideoIDs.count) 个视频?",
            isPresented: $showBatchDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除 \(selectedVideoIDs.count) 个视频记录", role: .destructive) {
                performBatchDelete()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作会从数据库中移除这些视频的记录。已下载的视频文件保留在本地。")
        }
        // Delete 键快捷键
        .onDeleteCommand {
            if selectionMode, !selectedVideoIDs.isEmpty {
                // 勾选模式 + 有选中 → 批量删除
                showBatchDeleteConfirm = true
            } else if let v = focusedVideo {
                // 普通模式 + 当前详情视频 → 单删
                pendingDeleteVideo = v
            }
        }
    }

    @ViewBuilder
    private func videoContextMenu(_ video: Video) -> some View {
        if !video.isDownloaded {
            Button("下载视频", systemImage: "arrow.down.circle") {
                Task { await downloadVideo(video) }
            }
        }
        if video.isDownloaded && !video.isTranscribed {
            Button("生成文字稿", systemImage: "doc.text") {
                Task { await transcribeVideo(video) }
            }
        }
        if video.isTranscribed, video.markdownStatus != .idle {
            let llmReady = LLMConfig.enabled && LLMConfig.isReady
            Button(video.markdownStatus == .failed ? "重试生成 MD" : "生成 MD",
                   systemImage: video.markdownStatus == .failed ? "arrow.clockwise" : "sparkles") {
                generateMarkdown(for: video)
            }
            .disabled(!llmReady)
            .help(llmReady ? "用 LLM 把转写排版成 Markdown"
                          : "请先在设置里启用 AI 排版并配置 API Key")
        }
        if video.isDownloaded {
            Button("在 Finder 中显示", systemImage: "folder") {
                if let path = video.localPath {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            Divider()
        }
        // 任意视频都可触发刷新——用于把老数据 / 过期互动数同步到最新
        Button("刷新视频信息", systemImage: "arrow.clockwise") {
            Task { await refreshMetadata(for: video) }
        }
        Button("删除记录", systemImage: "trash", role: .destructive) {
            pendingDeleteVideo = video
        }
    }

    private func downloadVideo(_ video: Video) async {
        await DownloadCoordinator.shared.enqueue(video: video, context: modelContext)
    }

    private func transcribeVideo(_ video: Video) async {
        await TranscriptionCoordinator.shared.transcribe(video: video, context: modelContext)
    }

    // MARK: - 批量操作按钮(常驻顶部,始终可点)

    /// 常驻顶部 —— 不被详情面板遮挡
    /// - 未进入勾选模式:点一下 → 进入勾选模式,提示用户去勾视频
    /// - 勾选模式 + 无选中:点 → 退出勾选模式
    /// - 勾选模式 + 有选中:点 → 弹出下载 / 转写 / 退出菜单
    @ViewBuilder
    private var batchActionsMenu: some View {
        if selectionMode && !selectedVideoIDs.isEmpty {
            // 有选中 → 下拉菜单
            Menu {
                Button {
                    Task { await batchDownload() }
                } label: {
                    Label("下载选中视频 (\(pendingDownloadCount))", systemImage: "arrow.down.circle")
                }
                .disabled(pendingDownloadCount == 0)

                Button {
                    Task { await batchTranscribe() }
                } label: {
                    Label("转写选中视频 (\(pendingTranscribeCount))", systemImage: "doc.text")
                }
                .disabled(pendingTranscribeCount == 0)

                Button {
                    batchGenerateMarkdown()
                } label: {
                    Label("生成 MD (\(pendingMarkdownCount))", systemImage: "sparkles")
                }
                .disabled(pendingMarkdownCount == 0 || !llmReadyForBatch)

                Divider()

                Button(role: .destructive) {
                    showBatchDeleteConfirm = true
                } label: {
                    Label("删除选中视频 (\(selectedVideoIDs.count))", systemImage: "trash")
                }

                Divider()

                Button {
                    exitSelectionMode()
                } label: {
                    Label("退出勾选模式", systemImage: "xmark.circle")
                }
            } label: {
                batchActionLabel(text: "操作 \(selectedVideoIDs.count) 项",
                                 icon: "checklist",
                                 highlighted: true,
                                 showChevron: true)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("对已选中的 \(selectedVideoIDs.count) 项执行批量操作")
        } else {
            // 无选中 → 普通按钮(切换勾选模式)
            Button {
                if selectionMode {
                    exitSelectionMode()
                } else {
                    selectionMode = true
                    // 进入勾选模式时关闭详情面板,避免 460pt 列表区收得太窄
                    focusedVideo = nil
                }
            } label: {
                batchActionLabel(text: selectionMode ? "退出勾选" : "批量操作",
                                 icon: "checklist",
                                 highlighted: selectionMode,
                                 showChevron: false)
            }
            .buttonStyle(.plain)
            .help(selectionMode ? "退出勾选模式  (Esc)" : "进入勾选模式,选中视频后批量下载 / 转写")
        }
    }

    /// 批量操作按钮的统一外观
    private func batchActionLabel(text: String, icon: String, highlighted: Bool, showChevron: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
        }
        .foregroundStyle(highlighted ? .white : DS.Palette.textSecondary)
        .padding(.horizontal, DS.Spacing.s + 2)
        .padding(.vertical, DS.Spacing.xs + 1)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.s)
                .fill(highlighted ? DS.Palette.brandPink : DS.Palette.separator.opacity(0.18))
        )
    }

    /// 勾选模式提示条 —— 仅在勾选模式时浮现
    /// - 0 选中:提示"点击视频卡片进行选择"
    /// - N 选中:提示数量 + 直接给「下载 X」「转写 Y」操作按钮
    private var selectionInfoBar: some View {
        HStack(spacing: DS.Spacing.s) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.brandPink)
                if selectedVideoIDs.isEmpty {
                    Text("勾选模式 · 点击视频卡片进行选择")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                } else {
                    Text("已选 \(selectedVideoIDs.count) 项")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                }
            }

            Spacer()

            // 直接的操作按钮 —— 勾完无需再去顶部找菜单
            if !selectedVideoIDs.isEmpty {
                Button {
                    Task { await batchDownload() }
                } label: {
                    inlineActionLabel(icon: "arrow.down.circle.fill",
                                      text: "下载 \(pendingDownloadCount)",
                                      enabled: pendingDownloadCount > 0,
                                      color: DS.Palette.brandPink)
                }
                .buttonStyle(.plain)
                .disabled(pendingDownloadCount == 0)

                Button {
                    Task { await batchTranscribe() }
                } label: {
                    inlineActionLabel(icon: "doc.text.fill",
                                      text: "转写 \(pendingTranscribeCount)",
                                      enabled: pendingTranscribeCount > 0,
                                      color: DS.Palette.statusSuccess)
                }
                .buttonStyle(.plain)
                .disabled(pendingTranscribeCount == 0)

                Button {
                    batchGenerateMarkdown()
                } label: {
                    inlineActionLabel(icon: "sparkles",
                                      text: "生成 MD \(pendingMarkdownCount)",
                                      enabled: pendingMarkdownCount > 0 && llmReadyForBatch,
                                      color: DS.Palette.brandPink)
                }
                .buttonStyle(.plain)
                .disabled(pendingMarkdownCount == 0 || !llmReadyForBatch)
                .help(llmReadyForBatch ? "批量生成 AI 排版" : "请先在设置里启用 AI 排版并配置 API Key")

                Button {
                    showBatchDeleteConfirm = true
                } label: {
                    inlineActionLabel(icon: "trash.fill",
                                      text: "删除 \(selectedVideoIDs.count)",
                                      enabled: true,
                                      color: DS.Palette.brandPink)
                }
                .buttonStyle(.plain)
                .help("删除选中的视频记录(已下载文件保留在本地)")
            }

            Button {
                exitSelectionMode()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                    Text("退出勾选")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.horizontal, DS.Spacing.s)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.s)
                        .stroke(DS.Palette.separator, lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .help("退出勾选模式  (Esc)")
        }
        .padding(.horizontal, DS.Spacing.l)
        .padding(.vertical, DS.Spacing.xs + 2)
        .background(DS.Palette.brandPinkTint)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DS.Palette.brandPink.opacity(0.20))
                .frame(height: 0.5)
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// 提示条里"下载 / 转写"内嵌按钮的统一外观
    private func inlineActionLabel(icon: String, text: String, enabled: Bool, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.s)
                .fill(enabled ? color : color.opacity(0.35))
        )
    }

    private func exitSelectionMode() {
        selectionMode = false
        selectedVideoIDs.removeAll()
    }

    /// 单视频删除 —— 从 confirmationDialog 确认后调用
    private func performDeleteVideo(_ video: Video) {
        AppLog.ui.info("删除视频记录：\(video.awemeId) · \(video.title)")
        modelContext.delete(video)
        try? modelContext.save()
        // 如果当前详情面板显示的是这个视频,关闭它
        if focusedVideo?.awemeId == video.awemeId {
            focusedVideo = nil
        }
        pendingDeleteVideo = nil
    }

    /// 批量删除选中视频 —— 从 confirmationDialog 确认后调用
    private func performBatchDelete() {
        let ids = selectedVideoIDs
        let videosToDelete = filteredVideos.filter { ids.contains($0.awemeId) }
        AppLog.ui.info("批量删除视频：\(videosToDelete.count) 个")
        for v in videosToDelete {
            modelContext.delete(v)
        }
        try? modelContext.save()
        // 如果当前详情面板显示的视频被删了,关闭它
        if let focused = focusedVideo, ids.contains(focused.awemeId) {
            focusedVideo = nil
        }
        // 清空勾选并退出勾选模式
        exitSelectionMode()
    }

    /// 当前选中里"还没下载"的数量
    private var pendingDownloadCount: Int {
        selectedVideos.count(where: { !$0.isDownloaded })
    }

    /// 当前选中里"已下载但还没转写"的数量
    private var pendingTranscribeCount: Int {
        selectedVideos.count(where: { $0.isDownloaded && !$0.isTranscribed })
    }

    /// 当前选中里"已转写但还没生成 MD"的数量
    /// 包括 none 和 failed(running 中的不算,已在队列里)
    private var pendingMarkdownCount: Int {
        selectedVideos.count(where: {
            $0.isTranscribed && $0.markdownStatus != .idle && $0.markdownStatus != .running
        })
    }

    /// LLM 配置就绪(用于批量按钮的可用性)
    private var llmReadyForBatch: Bool {
        LLMConfig.enabled && LLMConfig.isReady
    }

    /// 当前被勾选的视频(只看 selectedVideoIDs,不再 ∪ 焦点)
    /// 单击仅查看详情,不应被算入批量操作目标
    private var selectedVideos: [Video] {
        filteredVideos.filter { selectedVideoIDs.contains($0.awemeId) }
    }

    private func batchDownload() async {
        for video in selectedVideos where !video.isDownloaded {
            await DownloadCoordinator.shared.enqueue(video: video, context: modelContext)
        }
    }

    private func batchTranscribe() async {
        for video in selectedVideos where video.isDownloaded && !video.isTranscribed {
            await TranscriptionCoordinator.shared.transcribe(video: video, context: modelContext)
        }
    }

    /// 批量触发 MD 生成 —— 跳过已 idle 的(running 已在队列中)
    private func batchGenerateMarkdown() {
        for video in selectedVideos
            where video.isTranscribed
                && video.markdownStatus != .idle
                && video.markdownStatus != .running {
            generateMarkdown(for: video)
        }
    }

    /// 单个视频触发 MD 生成(force: 让已 failed 的也能重跑)
    private func generateMarkdown(for video: Video) {
        MarkdownCoordinator.shared.generateMarkdown(
            video: video,
            context: modelContext,
            force: video.markdownStatus == .failed
        )
    }

    private func refreshMetadata(for video: Video) async {
        do {
            _ = try await VideoSync.refreshMetadata(for: video, context: modelContext)
        } catch {
            AppLog.whisper.error("刷新视频信息失败：\(error.localizedDescription)")
        }
    }
}