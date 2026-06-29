import XCTest
@testable import DouyinCollector

final class YTDLPServiceTests: XCTestCase {
    /// 基础健康检查：要求 yt-dlp 已下载
    func testYtDlpBinaryExists() throws {
        let exists = YTDLPService.isAvailable
        XCTAssertTrue(exists, "yt-dlp 二进制应已下载到 \(YTDLPService.expectedBinaryURL.path)")
    }

    /// 跳过实际抓取（需要网络 + cookie）
    func testFetchBloggerInfoPerformance() throws {
        // 仅在 CI 或开发环境跑；本地跳过
        try XCTSkipIf(true, "需要 cookie 和网络")
    }
}