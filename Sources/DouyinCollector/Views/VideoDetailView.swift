import SwiftUI
import SwiftData

/// 视频详情(Sheet) —— 用 Snapshot,零 SwiftData 订阅
/// ─────────────────────────────────────────────────
/// 核心:
/// - 接收 VideoSnapshot(值类型,打开 sheet 时拍快照)
/// - **完全不订阅 video 的 SwiftData 观察** —— progress 更新不会触发整树重渲
/// - Actions 区域需要查 video 对象时,按 ID 现查 modelContext(只查一次,不订阅)
struct VideoDetailView: View {
    let snapshot: VideoSnapshot

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Spacing.l) {
                // 顶部占位,给 panel 自己的关闭按钮留空间
                Color.clear.frame(height: 36)

                CoverSection(urlString: snapshot.coverURL, durationText: snapshot.durationText)
                TitleSection(title: snapshot.title)
                MetaSection(
                    duration: snapshot.durationText ?? "—",
                    dateText: snapshot.dateText,
                    likes: snapshot.likesText,
                    comments: snapshot.commentsText,
                    shares: snapshot.sharesText
                )
                ActionsSection(
                    videoID: snapshot.id,
                    rawTitle: snapshot.rawTitle,
                    publishDate: snapshot.publishDate,
                    isDownloaded: snapshot.isDownloaded,
                    isTranscribed: snapshot.isTranscribed,
                    localPath: snapshot.localPath,
                    bloggerNickname: snapshot.bloggerNickname,
                    markdownStatus: snapshot.markdownStatus,
                    markdownProgress: snapshot.markdownProgress,
                    markdownStage: snapshot.markdownStage
                )
            }
            .padding(.horizontal, DS.Spacing.l)
            .padding(.bottom, DS.Spacing.l)
        }
        .frame(minWidth: 380, idealWidth: 480, idealHeight: 640)
        .background(DS.Palette.bgWindow)
    }
}

// MARK: - Cover(CachedAsyncImage)

private struct CoverSection: View {
    let urlString: String?
    let durationText: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            CachedAsyncImage(urlString: urlString, contentMode: .fit) {
                Color.black.opacity(0.04)
            }
            .frame(maxHeight: 280)
            .clipShape(.rect(cornerRadius: DS.Radius.m))

            if let text = durationText {
                Text(text)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.70), in: .rect(cornerRadius: 4))
                    .padding(DS.Spacing.s)
            }
        }
    }
}

// MARK: - Title

private struct TitleSection: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(DS.Palette.textPrimary)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Meta

private struct MetaSection: View {
    let duration: String
    let dateText: String
    let likes: String
    let comments: String
    let shares: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(spacing: DS.Spacing.m) {
                MetaPill(icon: "clock", label: "时长", value: duration)
                MetaPill(icon: "calendar", label: "发布", value: dateText)
            }
            HStack(spacing: DS.Spacing.m) {
                MetaPill(icon: "heart.fill", label: "点赞", value: likes, tint: .pink)
                MetaPill(icon: "bubble.left.fill", label: "评论", value: comments)
                MetaPill(icon: "arrowshape.turn.up.right.fill", label: "分享", value: shares)
            }
        }
    }
}

// MARK: - Actions(自包含 @State,完全和 snapshot 状态脱钩)

private struct ActionsSection: View {
    let videoID: String
    let rawTitle: String
    let publishDate: Date?
    let isDownloaded: Bool
    let isTranscribed: Bool
    let localPath: String?
    let bloggerNickname: String

    // AI 排版状态快照
    let markdownStatus: MarkdownStatus
    let markdownProgress: Double
    let markdownStage: MarkdownStage

    @State private var isWorking = false
    @State private var isRefreshingMeta = false
    @State private var resultMessage: String?
    @State private var resultIsError = false

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        VStack(spacing: DS.Spacing.s) {
            // 主操作(根据当前 snapshot 状态判断显示哪个)
            if !isDownloaded {
                primaryButton("下载视频", systemImage: "arrow.down.circle.fill", action: download)
            } else if !isTranscribed {
                primaryButton("生成文字稿", systemImage: "doc.text.fill", action: transcribe)
            }

            HStack(spacing: DS.Spacing.s) {
                if isDownloaded, let path = localPath {
                    secondaryButton("Finder", systemImage: "folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    if isTranscribed {
                        secondaryButton("查看 TXT", systemImage: "doc.text") {
                            showTranscriptInFinder()
                        }
                        // AI 排版按钮 —— 完全由 markdownStatus 状态机驱动
                        markdownActionControl
                    }
                }

                Button {
                    Task { await refreshMeta() }
                } label: {
                    if isRefreshingMeta {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.s)
                    } else {
                        Label("刷新", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Spacing.s)
                    }
                }
                .buttonStyle(.plain)
                .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.m))
                .foregroundStyle(DS.Palette.textPrimary)
                .disabled(isRefreshingMeta)
            }

            if let msg = resultMessage {
                Text(msg)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .padding(.horizontal, DS.Spacing.s)
                    .padding(.vertical, DS.Spacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        (resultIsError ? DS.Palette.brandPink : DS.Palette.brandPink).opacity(0.08),
                        in: .rect(cornerRadius: DS.Radius.s)
                    )
            }
        }
    }

    /// AI 排版控件:状态机 → 按钮 / 进度条 / 引导
    @ViewBuilder
    private var markdownActionControl: some View {
        switch markdownStatus {
        case .running:
            // 进度条 + 阶段文字,不可点
            HStack(spacing: 6) {
                ProgressView(value: markdownProgress)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: .infinity)
                Text(markdownStageLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DS.Palette.statusRunning)
            }
            .padding(.horizontal, DS.Spacing.s)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.s)
            .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.m))

        case .idle:
            // 已生成 → 直接查看
            secondaryButton("查看 MD", systemImage: "doc.richtext") {
                showMarkdownInFinder()
            }

        case .disabled:
            // LLM 没配齐,引导用户去设置
            secondaryButton("设置 AI 排版", systemImage: "sparkles") {
                appState.openSettings()
            }

        case .none, .failed:
            // none / failed → 用户主动触发生成
            // LLM 没就绪就置灰,文案区分
            let llmReady = LLMConfig.enabled && LLMConfig.isReady
            secondaryButton(
                markdownStatus == .failed ? "重试生成 MD" : "生成 MD",
                systemImage: markdownStatus == .failed ? "arrow.clockwise" : "sparkles"
            ) {
                triggerMarkdownGeneration()
            }
            .opacity(llmReady ? 1.0 : 0.55)
            .help(llmReady ? "用 LLM 把转写排版成 Markdown" : "请先在设置里启用 AI 排版并配置 API Key")
        }
    }

    private var markdownStageLabel: String {
        switch markdownStage {
        case .call: return "排版中"
        case .save: return "保存中"
        }
    }

    private func primaryButton(_ title: String, systemImage: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.s)
        }
        .buttonStyle(.plain)
        .background(DS.Palette.brandPink, in: .rect(cornerRadius: DS.Radius.m))
        .disabled(isWorking)
    }

    private func secondaryButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.s)
        }
        .buttonStyle(.plain)
        .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.m))
                .foregroundStyle(DS.Palette.textPrimary)
    }

    // MARK: - 操作(按 videoID 现查 video)

    @Environment(AppState.self) private var appState

    private func fetchVideo() -> Video? {
        let id = videoID
        return try? modelContext.fetch(
            FetchDescriptor<Video>(predicate: #Predicate { $0.awemeId == id })
        ).first
    }

    private func download() async {
        isWorking = true
        resultMessage = nil
        defer { isWorking = false }
        guard let video = fetchVideo() else {
            resultMessage = "✗ 视频不存在"
            resultIsError = true
            return
        }
        await DownloadCoordinator.shared.enqueue(video: video, context: modelContext)
        resultMessage = video.isDownloaded ? "✓ 下载完成" : "✗ 下载失败,请查看日志"
        resultIsError = !video.isDownloaded
    }

    private func transcribe() async {
        isWorking = true
        resultMessage = nil
        defer { isWorking = false }
        guard let video = fetchVideo() else {
            resultMessage = "✗ 视频不存在"
            resultIsError = true
            return
        }
        await TranscriptionCoordinator.shared.transcribe(video: video, context: modelContext)
        resultMessage = video.isTranscribed ? "✓ 转写完成" : "✗ 转写失败,请查看日志"
        resultIsError = !video.isTranscribed
    }

    /// 用户在 UI 主动触发生成 MD
    private func triggerMarkdownGeneration() {
        guard let video = fetchVideo() else {
            resultMessage = "✗ 视频不存在"
            resultIsError = true
            return
        }
        guard LLMConfig.enabled else {
            resultMessage = "请先在设置里启用 AI 排版"
            resultIsError = true
            return
        }
        guard LLMConfig.isReady else {
            resultMessage = "AI 排版配置不完整(Base URL / API Key / Model)"
            resultIsError = true
            return
        }
        MarkdownCoordinator.shared.generateMarkdown(video: video, context: modelContext, force: true)
        resultMessage = "已开始生成 MD,完成后可在此查看"
        resultIsError = false
    }

    private func refreshMeta() async {
        isRefreshingMeta = true
        defer { isRefreshingMeta = false }
        guard let video = fetchVideo() else { return }
        do {
            let changed = try await VideoSync.refreshMetadata(for: video, context: modelContext)
            resultMessage = changed ? "✓ 已更新视频信息" : "已是最新数据,无变化"
            resultIsError = false
        } catch {
            resultMessage = "✗ 刷新失败:\(error.localizedDescription)"
            resultIsError = true
        }
    }

    private func showTranscriptInFinder() {
        let dir = FileStorage.transcriptDirectory(bloggerNickname)
        // 优先用新 baseName(YYYYMMDD-标题.txt),回退到老 awemeId.txt
        let baseName = FileStorage.videoBaseName(publishDate: publishDate, title: rawTitle)
        let candidates = [
            dir.appendingPathComponent("\(baseName).txt"),
            dir.appendingPathComponent("\(videoID).txt"),
        ]
        let fm = FileManager.default
        guard let hit = candidates.first(where: { fm.fileExists(atPath: $0.path) }) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([hit])
    }

    /// 在 Finder 高亮显示 .md 文件
    private func showMarkdownInFinder() {
        guard let url = markdownFileURL() else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// 找到 .md 文件:优先新 baseName,回退老 awemeId
    private func markdownFileURL() -> URL? {
        let dir = FileStorage.transcriptDirectory(bloggerNickname)
        let baseName = FileStorage.videoBaseName(publishDate: publishDate, title: rawTitle)
        let candidates = [
            dir.appendingPathComponent("\(baseName).md"),
            dir.appendingPathComponent("\(videoID).md"),
        ]
        let fm = FileManager.default
        return candidates.first(where: { fm.fileExists(atPath: $0.path) })
    }
}

// MARK: - Meta 单元

private struct MetaPill: View {
    let icon: String
    let label: String
    let value: String
    var tint: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint == .pink ? DS.Palette.brandPink : DS.Palette.textPrimary)
        }
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, DS.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.s))
    }
}
