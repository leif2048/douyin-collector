import Foundation
import AppKit

/// 全局图片缓存(替代 AsyncImage 的内置缓存,后者不够快)
/// ─────────────────────────────────────────────────
/// 核心目标:**首次加载后,后续访问 O(1) 命中,零网络 IO**。
/// AsyncImage 在 macOS 上每次重新创建 View 会触发 phase 切换,
/// 即使图片已在 URLCache 里。我们用 NSCache 显式缓存 + 显式加载,
/// 彻底避免重复 decode / 重复请求。
final class ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSURL, NSImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 500
        cache.totalCostLimit = 200 * 1024 * 1024  // 200 MB

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.urlCache = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024,
            diskPath: "douyin-collector-imagecache"
        )
        session = URLSession(configuration: config)
    }

    /// 同步查询(命中 → 直接返回 image,未命中 → nil)
    func cached(_ url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    /// 异步加载(命中立即返回,未命中 → 下载 + 缓存)
    func load(_ url: URL) async -> NSImage? {
        if let cached = cached(url) {
            return cached
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            guard let image = NSImage(data: data) else { return nil }
            // 估算成本:宽 × 高 × 4 byte (RGBA)
            let cost = Int(image.size.width * image.size.height * 4)
            cache.setObject(image, forKey: url as NSURL, cost: cost)
            return image
        } catch {
            return nil
        }
    }
}
