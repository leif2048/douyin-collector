import Foundation
import SwiftUI

/// 视频不可变快照(用于传给 VideoDetailView,避开 SwiftData 观察)
/// ─────────────────────────────────────────────────
/// 创建时一次性复制所有显示所需字段。VideoDetailView 拿到的是这个值类型,
/// 后续视频对象字段更新**不会**触发 Inspector 重渲。
///
/// 核心收益:
/// - 打开 Inspector 时,view 树**完全不需要**订阅 video 的 SwiftData 观察
/// - progress 更新、状态变化只影响 StatusSection 的本地 @State(如果还要)
/// - 关掉 Inspector 后,整棵树被释放,无内存压力
struct VideoSnapshot: Identifiable, Equatable {
    let id: String                       // awemeId
    let title: String                    // 显示用(去 # 后)
    let rawTitle: String                 // 原始标题(用于生成文件名)
    let coverURL: String?
    let durationText: String?
    let dateText: String
    let publishDate: Date?               // 用于生成文件名 baseName
    let likesText: String
    let commentsText: String
    let sharesText: String

    // 当前状态(打开时拍快照,后续如要看实时 progress 需要重新生成)
    let isDownloaded: Bool
    let isTranscribed: Bool
    let hasLocalFile: Bool
    let localPath: String?
    let bloggerNickname: String

    // AI 排版(MD)状态快照 —— 详情页按钮/进度条根据这个决策
    let markdownStatus: MarkdownStatus
    let markdownProgress: Double
    let markdownStage: MarkdownStage

    init(from video: Video) {
        self.id = video.awemeId
        self.title = VideoSnapshot.clean(video.title)
        self.rawTitle = video.title
        self.coverURL = video.coverURL
        self.durationText = video.duration > 0 ? video.formattedDuration : nil

        let df = RelativeDateTimeFormatter()
        df.unitsStyle = .abbreviated
        self.dateText = video.publishDate.map { df.localizedString(for: $0, relativeTo: .now) } ?? "未知"
        self.publishDate = video.publishDate

        self.likesText = Self.format(video.diggCount)
        self.commentsText = Self.format(video.commentCount)
        self.sharesText = Self.format(video.shareCount)

        self.isDownloaded = video.isDownloaded
        self.isTranscribed = video.isTranscribed
        self.hasLocalFile = video.localPath != nil
        self.localPath = video.localPath
        self.bloggerNickname = video.blogger?.nickname ?? ""

        self.markdownStatus = video.markdownStatus
        self.markdownProgress = video.markdownProgress
        self.markdownStage = video.markdownStage
    }

    private static func clean(_ raw: String) -> String {
        if let r = raw.range(of: " #") { return String(raw[..<r.lowerBound]) }
        if raw.hasSuffix("#") { return String(raw.dropLast()) }
        return raw
    }

    private static func format(_ n: Int) -> String {
        switch n {
        case 1_0000...: return String(format: "%.1f万", Double(n) / 10000)
        case 1000...:   return String(format: "%.1fk", Double(n) / 1000)
        default:        return "\(n)"
        }
    }
}
