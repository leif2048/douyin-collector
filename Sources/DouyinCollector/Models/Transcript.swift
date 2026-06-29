import Foundation
import SwiftData

/// 语音转写结果
@Model
final class Transcript {
    /// 完整文本（TXT 文件内容就是它）
    var text: String

    /// 带时间戳的 segments（JSON 序列化的 [Segment]）
    /// Segment = {start: Double, end: Double, text: String}
    /// 留作后续 SRT/字幕导出扩展用
    var segmentsJSON: String

    /// 检测到的语言（zh / en 等）
    var language: String

    /// 使用的模型（whisper-medium / whisper-large-v3）
    var modelUsed: String

    /// 转写耗时（秒）
    var transcriptionDuration: Double

    /// 创建时间
    var createdAt: Date

    /// AI 排版后的 markdown 全文(包含 frontmatter);nil 表示未生成或失败
    var markdownText: String?

    /// 关联的视频（inverse 由 Video.transcript 维护）
    var video: Video?

    init(
        text: String,
        segmentsJSON: String = "[]",
        language: String = "zh",
        modelUsed: String = "whisper-medium",
        transcriptionDuration: Double = 0,
        createdAt: Date = .now,
        markdownText: String? = nil
    ) {
        self.text = text
        self.segmentsJSON = segmentsJSON
        self.language = language
        self.modelUsed = modelUsed
        self.transcriptionDuration = transcriptionDuration
        self.createdAt = createdAt
        self.markdownText = markdownText
    }

    /// 文件大小（人类可读）
    var textSize: String {
        let bytes = text.utf8.count
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        return formatter.string(fromByteCount: Int64(bytes))
    }
}