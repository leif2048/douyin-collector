import Foundation
import SwiftData

/// 下载任务协调器:管理并发、状态、进度
/// MVP 阶段:@MainActor 单线程 + 单串行队列(避免 SwiftData 跨 actor + 抖音风控)
///
/// 实时通知:status 变化立即 post;
/// progress 高频更新(yt-dlp 每 ~100ms)经过 `maybePostProgress` 节流,
/// progress 跨过 1% 阈值才 post,避免每个下载任务每秒触发数十次通知。
@MainActor
final class DownloadCoordinator {
    static let shared = DownloadCoordinator()

    private var queue: [String] = []  // awemeId 队列
    private var isRunning = false
    private let throttle = ProgressThrottle()

    /// 广播状态变化 —— 让 VideoGridView 精准更新单格
    private func postDownloadStateChange(
        awemeId: String, status: String, progress: Double
    ) {
        throttle.record(awemeId: awemeId, progress: progress)
        NotificationCenter.default.post(
            name: .downloadStateChanged,
            object: nil,
            userInfo: [
                "awemeId": awemeId,
                "status": status,
                "progress": progress,
            ]
        )
    }

    func enqueue(video: Video, context: ModelContext) async {
        guard video.localPath == nil || !video.isDownloaded else { return }
        let id = video.awemeId
        if queue.contains(id) { return }

        queue.append(id)
        video.downloadStatus = .downloading
        video.downloadProgress = 0
        try? context.save()
        postDownloadStateChange(
            awemeId: id, status: "downloading", progress: 0
        )

        await processNext(context: context)
    }

    private func processNext(context: ModelContext) async {
        guard !isRunning, !queue.isEmpty else { return }
        isRunning = true
        defer { isRunning = false }

        while let awemeId = queue.first {
            queue.removeFirst()

            let descriptor = FetchDescriptor<Video>(
                predicate: #Predicate { $0.awemeId == awemeId }
            )
            guard let video = try? context.fetch(descriptor).first,
                  let blogger = video.blogger else {
                AppLog.download.error("视频 \(awemeId) 找不到对应博主")
                continue
            }

            if video.isDownloaded { continue }

            let meta = VideoMeta(
                awemeId: video.awemeId,
                title: video.title,
                duration: video.duration,
                coverURL: video.coverURL,
                publishDate: video.publishDate,
                diggCount: video.diggCount,
                commentCount: video.commentCount,
                shareCount: video.shareCount,
                collectCount: video.collectCount,
                authorNickname: nil,    // Video 是已入库记录,作者信息已在 Blogger.nickname
                authorAvatarURL: nil
            )

            let dir = FileStorage.bloggerDirectory(blogger.nickname)
            let baseName = FileStorage.videoBaseName(publishDate: video.publishDate, title: video.title)
            AppLog.download.info("开始下载:\(baseName)")

            do {
                let fileURL = try await YTDLPService.shared.download(
                    video: meta,
                    outputDirectory: dir,
                    baseFilename: baseName
                ) { progress in
                    Task { @MainActor in
                        video.downloadProgress = progress
                        try? context.save()
                        if self.throttle.shouldPost(awemeId: awemeId, progress: progress) {
                            self.postDownloadStateChange(awemeId: awemeId, status: "downloading", progress: progress)
                        }
                    }
                }

                video.localPath = fileURL.path
                video.isDownloaded = true
                video.downloadStatus = .idle
                video.downloadProgress = 1.0
                try? context.save()
                postDownloadStateChange(
                    awemeId: awemeId, status: "idle", progress: 1.0
                )
                throttle.clear(awemeId)

                AppLog.download.info("下载完成:\(fileURL.path)")
            } catch {
                video.downloadStatus = .failed
                try? context.save()
                postDownloadStateChange(
                    awemeId: awemeId, status: "failed", progress: 0
                )
                throttle.clear(awemeId)
                AppLog.download.error("下载失败：\(error.localizedDescription)")
            }
        }
    }
}