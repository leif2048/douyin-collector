import SwiftUI

/// 替代 AsyncImage,使用全局 ImageCache,避免重复网络请求
/// ─────────────────────────────────────────────────
/// 关键优化:
/// - URL 不变 → 不重渲(用 .task(id:))
/// - 命中缓存 → 0 网络 IO,O(1) 拿到 image
/// - 未命中 → 后台下载 + 缓存
struct CachedAsyncImage<Placeholder: View>: View {
    let urlString: String?
    let contentMode: ContentMode
    let placeholder: () -> Placeholder

    @State private var image: NSImage?
    @State private var loadFailed = false

    init(
        urlString: String?,
        contentMode: ContentMode = .fit,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.urlString = urlString
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    var body: some View {
        ZStack {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: urlString) {
            // URL 变化才会重新触发 task,同 URL 不重复
            await loadIfNeeded()
        }
    }

    private func loadIfNeeded() async {
        guard let urlString, let url = URL(string: urlString) else {
            image = nil
            loadFailed = true
            return
        }
        // 同步查缓存
        if let cached = ImageCache.shared.cached(url) {
            image = cached
            loadFailed = false
            return
        }
        // 异步加载
        let loaded = await ImageCache.shared.load(url)
        if urlString == self.urlString {  // 防止快速切换导致的竞态
            image = loaded
            loadFailed = (loaded == nil)
        }
    }
}

// 便捷初始化(常用 placeholder)
extension CachedAsyncImage where Placeholder == AnyView {
    static func simple(urlString: String?, contentMode: ContentMode = .fit) -> CachedAsyncImage<AnyView> {
        CachedAsyncImage(urlString: urlString, contentMode: contentMode) {
            AnyView(Color.black.opacity(0.04))
        }
    }
}
