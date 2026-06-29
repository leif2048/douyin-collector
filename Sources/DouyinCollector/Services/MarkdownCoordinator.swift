import Foundation
import SwiftData

/// AI 排版(MD)编排 —— 仿 TranscriptionCoordinator 的队列式单例
/// ─────────────────────────────────────────────────
/// 与转写流程解耦,完全由用户在详情页主动触发。
///
/// 状态机(video.markdownStatus):
///   none      初始 / 用户从未生成
///   running   正在调 LLM
///   idle      磁盘已有 .md + 写回 transcript.markdownText
///   failed    本次失败(用户在 UI 重试即可)
///   disabled  LLMConfig 开关未开或缺字段(由 UI 写入)
///
/// 实时通知:每次改 status/progress 都 post `.markdownStateChanged`,
/// VideoGridView 监听后调对应 cell 的 updateMarkdownState 局部刷新,
/// 避免 reloadData 造成的整列闪烁。
@MainActor
final class MarkdownCoordinator {
    static let shared = MarkdownCoordinator()

    /// 进度区间(LLM 阶段不像 whisper 有秒级粒度,只标阶段)
    private static let callEnd = 0.55
    private static let saveEnd = 0.92

    private var queue: [String] = []
    private var isRunning = false

    /// 广播状态变化 —— 让监听者(VideoGridView)精准更新单格
    private func postStateChange(awemeId: String, status: String, progress: Double) {
        NotificationCenter.default.post(
            name: .markdownStateChanged,
            object: nil,
            userInfo: [
                "awemeId": awemeId,
                "status": status,
                "progress": progress,
            ]
        )
    }

    /// 用户主动触发的入口
    /// - Parameters:
    ///   - video: 目标视频
    ///   - context: SwiftData 上下文
    ///   - force: true 时即使已 idle 也重新生成(覆盖)
    func generateMarkdown(video: Video, context: ModelContext, force: Bool = false) {
        let id = video.awemeId
        guard !queue.contains(id) else { return }

        // 已 idle 且非强制 → 跳过,避免误触发覆盖
        if video.markdownStatus == .idle, !force { return }
        // 还没转写 → 不接活
        guard video.isTranscribed else { return }

        queue.append(id)
        video.markdownStatus = .running
        video.markdownProgress = 0.05
        video.markdownStage = .call
        try? context.save()
        postStateChange(awemeId: id, status: "running", progress: 0.05)

        Task { await processNext(context: context) }
    }

    private func processNext(context: ModelContext) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        while let awemeId = queue.first {
            queue.removeFirst()

            let descriptor = FetchDescriptor<Video>(
                predicate: #Predicate { $0.awemeId == awemeId }
            )
            guard let video = try? context.fetch(descriptor).first,
                  let blogger = video.blogger else { continue }

            // 取出原始转写文本
            guard let transcript = video.transcript, !transcript.text.isEmpty else {
                video.markdownStatus = .failed
                video.markdownStage = .call
                video.markdownProgress = 0
                try? context.save()
                postStateChange(awemeId: awemeId, status: "failed", progress: 0)
                AppLog.whisper.error("MD 排版失败:无转写文本 \(awemeId)")
                continue
            }

            // 准备路径(与 .txt 同 baseName,同目录)
            let txtDir = FileStorage.transcriptDirectory(blogger.nickname)
            let baseName = FileStorage.videoBaseName(publishDate: video.publishDate, title: video.title)
            let mdURL = txtDir.appendingPathComponent("\(baseName).md")

            let ctx = MarkdownFormatter.Context(
                videoTitle: video.title,
                bloggerNickname: blogger.nickname,
                durationText: video.formattedDuration,
                publishDateText: video.publishDate?.formatted(date: .numeric, time: .omitted) ?? "未知"
            )

            AppLog.whisper.info("开始 AI 排版:\(baseName).md")
            do {
                // 阶段 1: 调 LLM
                video.markdownStage = .call
                video.markdownProgress = Self.callEnd
                try? context.save()
                postStateChange(awemeId: awemeId, status: "running", progress: Self.callEnd)

                let md = try await MarkdownFormatter.format(
                    rawTranscript: transcript.text,
                    context: ctx
                )

                // 阶段 2: 写盘
                video.markdownStage = .save
                video.markdownProgress = Self.saveEnd
                try? context.save()
                postStateChange(awemeId: awemeId, status: "running", progress: Self.saveEnd)
                try md.write(to: mdURL, atomically: true, encoding: .utf8)

                // 完成
                transcript.markdownText = md
                video.markdownStatus = .idle
                video.markdownProgress = 1.0
                video.markdownStage = .call
                try? context.save()
                postStateChange(awemeId: awemeId, status: "idle", progress: 1.0)
                AppLog.whisper.info("AI 排版完成:\(mdURL.path)")
            } catch {
                video.markdownStatus = .failed
                video.markdownStage = .call
                video.markdownProgress = 0
                try? context.save()
                postStateChange(awemeId: awemeId, status: "failed", progress: 0)
                AppLog.whisper.error("AI 排版失败:\(error.localizedDescription)")
            }
        }
    }
}