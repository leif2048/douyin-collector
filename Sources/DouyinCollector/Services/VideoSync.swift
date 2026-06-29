import Foundation
import SwiftData

/// 把 yt-dlp 拉到的视频元数据同步到 SwiftData
/// 策略：以 awemeId 为唯一键，存在则更新（增量），不存在则插入
enum VideoSync {
    static func sync(blogger: Blogger, metas: [VideoMeta], context: ModelContext) async {
        for meta in metas {
            let awemeId = meta.awemeId
            // 查询是否已存在
            let descriptor = FetchDescriptor<Video>(
                predicate: #Predicate { $0.awemeId == awemeId }
            )
            if let existing = try? context.fetch(descriptor).first {
                // 更新互动数据（标题、封面等一般不变）
                existing.diggCount = meta.diggCount
                existing.commentCount = meta.commentCount
                existing.shareCount = meta.shareCount
                existing.collectCount = meta.collectCount
                existing.blogger = blogger  // 重新绑定（迁移场景）
            } else {
                let video = Video(
                    awemeId: meta.awemeId,
                    title: meta.title,
                    duration: meta.duration,
                    coverURL: meta.coverURL,
                    publishDate: meta.publishDate,
                    diggCount: meta.diggCount,
                    commentCount: meta.commentCount,
                    shareCount: meta.shareCount,
                    collectCount: meta.collectCount
                )
                video.blogger = blogger
                context.insert(video)
            }
        }
    }

    /// 用 yt-dlp 重新拉取单条视频的完整元数据并回填（title / duration / coverURL /
    /// publishDate / 互动数据）。本地无"用户编辑"概念，任意字段差异都覆盖。
    /// - Returns: 是否有字段变化
    @discardableResult
    static func refreshMetadata(for video: Video, context: ModelContext) async throws -> Bool {
        let url = "https://www.douyin.com/video/\(video.awemeId)"
        let info = try await YTDLPService.shared.fetchVideoInfo(url: url)
        let meta = info.meta
        var changed = false
        if video.title != meta.title { video.title = meta.title; changed = true }
        if video.duration != meta.duration { video.duration = meta.duration; changed = true }
        if video.coverURL != meta.coverURL { video.coverURL = meta.coverURL; changed = true }
        if video.publishDate != meta.publishDate { video.publishDate = meta.publishDate; changed = true }
        if video.diggCount != meta.diggCount { video.diggCount = meta.diggCount; changed = true }
        if video.commentCount != meta.commentCount { video.commentCount = meta.commentCount; changed = true }
        if video.shareCount != meta.shareCount { video.shareCount = meta.shareCount; changed = true }
        if video.collectCount != meta.collectCount { video.collectCount = meta.collectCount; changed = true }
        if changed {
            try context.save()
        }
        return changed
    }

    /// 串行刷新某个博主名下所有视频的元数据。失败不中断。
    /// - Parameter onProgress: `(done, total)` 回调，主线程调用
    @discardableResult
    static func refreshAllMetadata(
        in blogger: Blogger,
        context: ModelContext,
        onProgress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }
    ) async throws -> (succeeded: Int, failed: Int) {
        let secUid = blogger.secUid
        let descriptor = FetchDescriptor<Video>(
            predicate: #Predicate { $0.blogger?.secUid == secUid }
        )
        let videos = try context.fetch(descriptor)
        let total = videos.count
        var succeeded = 0
        var failed = 0
        for (idx, video) in videos.enumerated() {
            do {
                _ = try await refreshMetadata(for: video, context: context)
                succeeded += 1
            } catch {
                failed += 1
                AppLog.whisper.error("刷新元数据失败 [\(video.awemeId)]：\(error.localizedDescription)")
            }
            onProgress(idx + 1, total)
        }
        return (succeeded, failed)
    }
}