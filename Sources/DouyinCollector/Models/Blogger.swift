import Foundation
import SwiftData

/// 博主（一对一对应抖音 sec_uid）
@Model
final class Blogger {
    /// 抖音 sec_uid（唯一标识，不会变）
    @Attribute(.unique) var secUid: String

    /// 抖音昵称
    var nickname: String

    /// 头像 URL
    var avatarURL: String?

    /// 视频总数（拉取时 yt-dlp 返回，可能滞后）
    var videoCount: Int

    /// 添加时间
    var addedAt: Date

    /// 最后一次拉取视频列表时间
    var lastFetchedAt: Date?

    /// 关联的视频列表（博主删除时级联删除）
    @Relationship(deleteRule: .cascade, inverse: \Video.blogger)
    var videos: [Video] = []

    init(
        secUid: String,
        nickname: String,
        avatarURL: String? = nil,
        videoCount: Int = 0,
        addedAt: Date = .now
    ) {
        self.secUid = secUid
        self.nickname = nickname
        self.avatarURL = avatarURL
        self.videoCount = videoCount
        self.addedAt = addedAt
    }
}