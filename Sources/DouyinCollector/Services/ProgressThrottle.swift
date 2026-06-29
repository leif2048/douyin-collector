import Foundation

/// 进度广播节流器:避免高频回调(yt-dlp ~100ms / whisper ~500ms)每秒触发数十次通知
/// 只在 progress 跨过 1% 阈值或完成(>=1.0)时才允许广播
@MainActor
final class ProgressThrottle {
    private var lastPosted: [String: Double] = [:]

    /// 判断是否应该广播本次进度
    func shouldPost(awemeId: String, progress: Double) -> Bool {
        let last = lastPosted[awemeId] ?? -1
        return progress - last >= 0.01 || progress >= 1.0
    }

    /// 记录本次已广播的进度
    func record(awemeId: String, progress: Double) {
        lastPosted[awemeId] = progress
    }

    /// 清理记录(任务完成/失败后调用，下次重新入队阈值干净)
    func clear(_ awemeId: String) {
        lastPosted.removeValue(forKey: awemeId)
    }
}
