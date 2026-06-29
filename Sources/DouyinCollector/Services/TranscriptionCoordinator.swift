import Foundation
import SwiftData

/// 转写流程编排：抽音频 → whisper → 保存 TXT → 更新模型
/// ─────────────────────────────────────────────────
/// 实时通知:status / stage 变化立即 post;
/// progress 高频更新(WhisperService 每 100~500ms + pumpHeartbeat 每 1s)
/// 会先经过 `maybePostProgress` 节流,只在 progress 跨过 1% 阈值时才 post,
/// 避免一个转写任务每秒触发数十次通知。
@MainActor
final class TranscriptionCoordinator {
    static let shared = TranscriptionCoordinator()

    enum TranscriptionError: LocalizedError {
        case videoMissing

        var errorDescription: String? {
            switch self {
            case .videoMissing: return "视频文件不存在或为空，请重新下载"
            }
        }
    }

    /// 三阶段的进度区间（保持和详情页/列表行展示一致）
    private static let extractEnd = 0.10
    private static let transcribeEnd = 0.95
    private static let whisperProgressFloor = extractEnd
    private static let whisperProgressSpan = transcribeEnd - extractEnd  // 0.85

    private var queue: [String] = []
    private var isRunning = false
    private let throttle = ProgressThrottle()

    /// 广播状态变化 —— 让 VideoGridView 精准更新单格
    private func postTranscriptStateChange(
        awemeId: String, status: String, progress: Double, stage: String
    ) {
        throttle.record(awemeId: awemeId, progress: progress)
        NotificationCenter.default.post(
            name: .transcriptStateChanged,
            object: nil,
            userInfo: [
                "awemeId": awemeId,
                "status": status,
                "progress": progress,
                "stage": stage,
            ]
        )
    }

    func transcribe(video: Video, context: ModelContext) async {
        let id = video.awemeId
        guard !queue.contains(id), !video.isTranscribed else { return }

        // 前置检查
        guard let localPath = video.localPath else {
            video.transcriptStatus = .failed
            try? context.save()
            AppLog.whisper.error("视频未下载，无法转写：\(id)")
            return
        }
        // 严格检查输入文件：是普通文件且 size > 0
        // 避免 localPath 指向已删除的目录残留 / 0 字节文件导致 ffmpeg/whisper 行为异常
        var isDir: ObjCBool = false
        let fileExists = FileManager.default.fileExists(atPath: localPath, isDirectory: &isDir)
        let attrs = fileExists ? try? FileManager.default.attributesOfItem(atPath: localPath) : nil
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        guard fileExists, !isDir.boolValue, size > 0 else {
            video.transcriptStatus = .failed
            video.isDownloaded = false  // 标记下载失效，提示用户重新下载
            video.localPath = nil
            try? context.save()
            AppLog.whisper.error("视频文件已失效（不存在/为空），请重新下载：\(id) (path=\(localPath), size=\(size))")
            return
        }

        guard WhisperService.isReady else {
            video.transcriptStatus = .modelMissing
            try? context.save()
            AppLog.whisper.error("whisper 环境未就绪")
            return
        }

        queue.append(id)
        video.transcriptStatus = .running
        video.transcriptStage = .extract
        video.transcriptProgress = 0
        try? context.save()
        postTranscriptStateChange(
            awemeId: id, status: "running", progress: 0, stage: "extract"
        )

        await processNext(context: context)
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

            do {
                let start = Date()
                AppLog.whisper.info("开始转写：\(video.title)")

                // 1. 抽音频（fast：ffmpeg 直接 await，失败立即 throw，避免心跳凑 10% 期间的虚假等待）
                video.transcriptStage = .extract
                video.transcriptProgress = 0
                try? context.save()
                postTranscriptStateChange(
                    awemeId: awemeId, status: "running", progress: 0, stage: TranscriptStage.extract.rawValue
                )
                // 此时 video.localPath 已经在入口的"严格检查"中确认是有效文件
                guard let path = video.localPath else {
                    throw TranscriptionError.videoMissing
                }
                let audioURL = try await FFmpegService.extractAudio(videoPath: path)

                // 2. whisper 转写
                video.transcriptStage = .transcribe
                video.transcriptProgress = Self.extractEnd
                try? context.save()
                postTranscriptStateChange(
                    awemeId: awemeId,
                    status: "running",
                    progress: Self.extractEnd,
                    stage: TranscriptStage.transcribe.rawValue
                )

                // 探测音频总时长，用于归一化进度。拿不到就退化为纯心跳推进
                let total = await FFmpegService.audioDuration(videoPath: audioURL.path)

                // 没有 total 时启一个后台心跳任务，避免主线程傻等（whisper 自身跑完即可推进）
                let heartbeatTask: Task<Void, Never>? = (total == nil)
                    ? Task { [weak self] in
                        await self?.pumpHeartbeat(
                            video: video,
                            context: context,
                            until: 0.90,
                            startedAt: Date(),
                            step: 0.01,
                            intervalMs: 1000,
                            awemeId: awemeId
                        )
                    }
                    : nil

                let transcribeTask = Task { () -> TranscriptResult in
                    try await WhisperService.transcribe(audioURL: audioURL) { currentSeconds in
                        Task { @MainActor in
                            // rawProgress 是当前处理到的音频秒数；除以总时长归一化到 0~1
                            let relative: Double
                            if let total, total > 0 {
                                relative = min(max(currentSeconds / total, 0), 1)
                            } else {
                                relative = 0
                            }
                            let normalized = Self.whisperProgressFloor + relative * Self.whisperProgressSpan
                            if normalized > video.transcriptProgress {
                                video.transcriptProgress = min(normalized, Self.transcribeEnd)
                                try? context.save()
                                if self.throttle.shouldPost(awemeId: awemeId, progress: normalized) {
                                    self.postTranscriptStateChange(
                                        awemeId: awemeId,
                                        status: "running",
                                        progress: normalized,
                                        stage: TranscriptStage.transcribe.rawValue
                                    )
                                }
                            }
                        }
                    }
                }
                let result = try await transcribeTask.value
                heartbeatTask?.cancel()

                // 3. 保存到模型
                video.transcriptStage = .save
                video.transcriptProgress = Self.transcribeEnd
                try? context.save()
                postTranscriptStateChange(
                    awemeId: awemeId,
                    status: "running",
                    progress: Self.transcribeEnd,
                    stage: TranscriptStage.save.rawValue
                )

                let transcript = Transcript(
                    text: result.text,
                    segmentsJSON: result.segmentsJSON,
                    language: result.language,
                    modelUsed: "whisper-medium",
                    transcriptionDuration: Date().timeIntervalSince(start)
                )
                transcript.video = video
                video.transcript = transcript
                video.isTranscribed = true
                video.transcriptStatus = .idle
                video.transcriptProgress = 1.0
                video.transcriptStage = .extract

                // 4. 导出 TXT 文件:与 mp4 同 baseName 同目录
                //    用 "YYYYMMDD-清洗标题.txt",Finder 中天然挨着视频
                let txtDir = FileStorage.transcriptDirectory(blogger.nickname)
                let baseName = FileStorage.videoBaseName(publishDate: video.publishDate, title: video.title)
                let txtURL = txtDir.appendingPathComponent("\(baseName).txt")
                // 顺手清理:旧 awemeId.txt / 老 title.txt 残留
                let legacyById = txtDir.appendingPathComponent("\(video.awemeId).txt")
                let legacySafe = video.title.replacingOccurrences(of: "/", with: "_")
                let legacyByTitle = txtDir.appendingPathComponent("\(legacySafe).txt")
                let header = """
                标题：\(video.title)
                作者：\(blogger.nickname)
                时长：\(video.formattedDuration)
                发布时间：\(video.publishDate?.formatted(date: .numeric, time: .omitted) ?? "未知")
                转写模型：whisper-medium
                转写时间：\(transcript.createdAt.formatted(date: .numeric, time: .standard))

                ==========================================

                """
                try (header + result.text).write(to: txtURL, atomically: true, encoding: .utf8)
                // 清理老命名残留(避免与新文件并存)
                for legacy in [legacyById, legacyByTitle] where legacy != txtURL {
                    try? FileManager.default.removeItem(at: legacy)
                }

                try? context.save()
                AppLog.whisper.info("转写完成:\(txtURL.path)")
                postTranscriptStateChange(
                    awemeId: awemeId, status: "idle", progress: 1.0, stage: ""
                )
                throttle.clear(awemeId)

                // 5. 清理临时音频
                try? FileManager.default.removeItem(at: audioURL)
            } catch {
                video.transcriptStatus = .failed
                video.transcriptStage = .extract
                try? context.save()
                postTranscriptStateChange(
                    awemeId: awemeId, status: "failed", progress: 0, stage: ""
                )
                throttle.clear(awemeId)
                AppLog.whisper.error("转写失败：\(error.localizedDescription)")
            }
        }
    }

    /// 用心跳把进度从当前值慢慢推到上限（用于底层 API 不暴露进度的情况）
    /// 每秒推进 step（默认 0.005 ≈ 0.5%），上限 `until`
    private func pumpHeartbeat(
        video: Video,
        context: ModelContext,
        until upperBound: Double,
        startedAt: Date,
        step: Double = 0.005,
        intervalMs: UInt64 = 1000,
        awemeId: String
    ) async {
        let deadline = startedAt.addingTimeInterval(1800)  // 最多跑半小时，避免僵死
        while Date() < deadline, video.transcriptProgress < upperBound {
            try? await Task.sleep(nanoseconds: intervalMs * 1_000_000)
            if video.transcriptProgress >= upperBound { break }
            video.transcriptProgress = min(video.transcriptProgress + step, upperBound)
            try? context.save()
            // 节流:progress 跨过 1% 才广播
            if self.throttle.shouldPost(awemeId: awemeId, progress: video.transcriptProgress) {
                self.postTranscriptStateChange(
                    awemeId: awemeId,
                    status: "running",
                    progress: video.transcriptProgress,
                    stage: TranscriptStage.transcribe.rawValue
                )
            }
        }
    }
}