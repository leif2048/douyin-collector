import Foundation
import SwiftData

// MARK: - 状态枚举(编译期安全,替代散落各处的字符串比较)

/// 下载任务状态
enum DownloadStatus: String, Codable, CaseIterable {
    case idle        = "idle"
    case downloading = "downloading"
    case failed      = "failed"
}

/// 转写任务状态
enum TranscriptStatus: String, Codable, CaseIterable {
    case idle         = "idle"
    case running      = "running"
    case failed       = "failed"
    case modelMissing = "model_missing"
}

/// 转写阶段
enum TranscriptStage: String, Codable, CaseIterable {
    case extract    = "extract"
    case transcribe = "transcribe"
    case save       = "save"
}

/// AI 排版(MD)任务状态
enum MarkdownStatus: String, Codable, CaseIterable {
    case none     = "none"
    case running  = "running"
    case idle     = "idle"
    case failed   = "failed"
    case disabled = "disabled"
}

/// AI 排版(MD)生成阶段
enum MarkdownStage: String, Codable, CaseIterable {
    case call = "call"
    case save = "save"
}

/// 视频元数据 + 下载/转写状态
@Model
final class Video {
    /// 抖音 aweme_id（唯一）
    @Attribute(.unique) var awemeId: String

    /// 视频标题 / 文案
    var title: String

    /// 时长（秒）
    var duration: Int

    /// 封面图 URL
    var coverURL: String?

    /// 发布时间
    var publishDate: Date?

    /// 互动数据
    var diggCount: Int
    var commentCount: Int
    var shareCount: Int
    var collectCount: Int

    /// 本地路径（下载完成后才有）
    var localPath: String?

    // ── 状态存储(底层 String;外部通过 @Transient enum 属性访问) ──

    /// 下载状态
    var isDownloaded: Bool = false
    /// 下载进度 0.0 ~ 1.0
    var downloadProgress: Double = 0
    /// 下载任务状态(存储)
    var downloadStatusRaw: String = DownloadStatus.idle.rawValue

    /// 转写状态
    var isTranscribed: Bool = false
    var transcriptStatusRaw: String = TranscriptStatus.idle.rawValue
    /// 转写进度 0.0 ~ 1.0
    var transcriptProgress: Double = 0
    /// 转写阶段(存储)
    var transcriptStageRaw: String = TranscriptStage.extract.rawValue

    /// AI 排版(MD)状态 —— 与转写解耦,由用户主动触发
    var markdownStatusRaw: String = MarkdownStatus.none.rawValue
    /// MD 生成进度 0.0 ~ 1.0(LLM 阶段不像 whisper 有秒级进度,这里只标阶段)
    var markdownProgress: Double = 0
    /// MD 生成阶段(存储)
    var markdownStageRaw: String = MarkdownStage.call.rawValue

    // ── 类型安全的 enum 访问器(@Transient 不持久化,由上面的 String 属性负责存储) ──

    @Transient
    var downloadStatus: DownloadStatus {
        get { DownloadStatus(rawValue: downloadStatusRaw) ?? .idle }
        set { downloadStatusRaw = newValue.rawValue }
    }

    @Transient
    var transcriptStatus: TranscriptStatus {
        get { TranscriptStatus(rawValue: transcriptStatusRaw) ?? .idle }
        set { transcriptStatusRaw = newValue.rawValue }
    }

    @Transient
    var transcriptStage: TranscriptStage {
        get { TranscriptStage(rawValue: transcriptStageRaw) ?? .extract }
        set { transcriptStageRaw = newValue.rawValue }
    }

    @Transient
    var markdownStatus: MarkdownStatus {
        get { MarkdownStatus(rawValue: markdownStatusRaw) ?? .none }
        set { markdownStatusRaw = newValue.rawValue }
    }

    @Transient
    var markdownStage: MarkdownStage {
        get { MarkdownStage(rawValue: markdownStageRaw) ?? .call }
        set { markdownStageRaw = newValue.rawValue }
    }

    /// 排序权重：发布时间倒序时用
    var addedAt: Date = Date()

    /// 所属博主
    var blogger: Blogger?

    /// 转写结果（视频删除时级联删除）
    @Relationship(deleteRule: .cascade, inverse: \Transcript.video)
    var transcript: Transcript?

    init(
        awemeId: String,
        title: String,
        duration: Int,
        coverURL: String? = nil,
        publishDate: Date? = nil,
        diggCount: Int = 0,
        commentCount: Int = 0,
        shareCount: Int = 0,
        collectCount: Int = 0
    ) {
        self.awemeId = awemeId
        self.title = title
        self.duration = duration
        self.coverURL = coverURL
        self.publishDate = publishDate
        self.diggCount = diggCount
        self.commentCount = commentCount
        self.shareCount = shareCount
        self.collectCount = collectCount
    }

    /// 格式化时长为 mm:ss 或 hh:mm:ss
    var formattedDuration: String {
        let h = duration / 3600
        let m = (duration % 3600) / 60
        let s = duration % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}