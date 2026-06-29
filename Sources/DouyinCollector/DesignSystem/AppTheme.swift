import SwiftUI
import AppKit

/// 应用主题(换肤)模型 + 持久化 + 运行时 hub
/// ─────────────────────────────────────────────────
/// 三个固定主题:经典红 / 浅灰白 / 酷炫黑。只影响 brand 色 + 顶部品牌头背景。
/// 侧边栏深色 / textPrimary / windowBackground 不动(不做全面 dark mode)。
///
/// 调用关系:
///   AppState.theme      —— SwiftUI 端的 @Observable 主题状态
///   ThemeRuntime.shared —— 进程级单例,AppKit (VideoCardItem) 同时读取
///   ThemePersistence    —— UserDefaults 落盘
enum AppTheme: String, CaseIterable, Identifiable {
    case red    // 经典红 #FE2C55(默认,与历史视觉一致)
    case light  // 浅灰白 #E5E5EA
    case black  // 酷炫黑 #1C1C1E

    var id: Self { self }

    var title: String {
        switch self {
        case .red:   return "经典红"
        case .light: return "浅灰白"
        case .black: return "酷炫黑"
        }
    }

    /// 简短说明(给设置页 swatch 下方副标题用)
    var subtitle: String {
        switch self {
        case .red:   return "默认抖音粉"
        case .light: return "柔和明亮"
        case .black: return "深沉酷炫"
        }
    }
}

// MARK: - 颜色

extension AppTheme {
    /// 主品牌色 —— DS.Palette.brandPink 现在透传这个
    var brand: Color {
        switch self {
        case .red:   return Color(red: 0.996, green: 0.173, blue: 0.333)
        case .light: return Color(red: 0.898, green: 0.898, blue: 0.918)
        case .black: return Color(red: 0.110, green: 0.110, blue: 0.118)
        }
    }

    /// AppKit 镜像 —— VideoCardItem 用
    var nsBrand: NSColor {
        switch self {
        case .red:   return NSColor(red: 0.996, green: 0.173, blue: 0.333, alpha: 1.0)
        case .light: return NSColor(red: 0.898, green: 0.898, blue: 0.918, alpha: 1.0)
        case .black: return NSColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1.0)
        }
    }

    /// 顶部品牌栏 前景文字 / 图标颜色 —— 浅灰白下白字看不见,翻成深色
    var brandHeaderForeground: Color {
        switch self {
        case .light: return DS.Palette.textPrimary
        case .red, .black: return .white
        }
    }

    /// 顶部品牌栏 圆形/搜索框 半透明底色 —— 配合 brandHeaderForeground
    var brandHeaderRingFill: Color {
        switch self {
        case .light: return Color.black.opacity(0.10)
        case .red, .black: return Color.white.opacity(0.22)
        }
    }

    /// 顶部品牌栏 圆角矩形描边
    var brandHeaderRingStroke: Color {
        switch self {
        case .light: return Color.black.opacity(0.08)
        case .red, .black: return Color.white.opacity(0.15)
        }
    }

    /// 顶部品牌栏背景渐变(同色 + 92% 同色,沿用现有视觉)
    var brandHeaderBackground: LinearGradient {
        LinearGradient(
            colors: [brand, brand.opacity(0.92)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - 运行时 hub

/// 进程级主题源,AppKit (无 SwiftUI environment) 通过这个读取最新主题。
/// SwiftUI 端通过 AppState.theme 观察,二者由 AppState.setTheme 同步。
///
/// 线程模型:
/// - `current` 读写都在 main thread(SwiftUI body / AppKit configure / 设置页点击)
/// - 为了让 DS.Palette 的非 actor-isolated 计算属性能读 current,用 nonisolated(unsafe)
/// - 写入路径 `set(_:)` 标 @MainActor 强制只能从 main 调
final class ThemeRuntime {
    static let shared = ThemeRuntime()

    nonisolated(unsafe) private(set) var current: AppTheme

    private init() {
        self.current = ThemePersistence.load()
    }

    /// 切换主题:更新内存 + 落盘 + 发通知
    /// 注意:SwiftUI 端的同步由 AppState.setTheme 负责(先改 self.theme 再调本方法)
    @MainActor
    func set(_ theme: AppTheme) {
        current = theme
        ThemePersistence.save(theme)
        NotificationCenter.default.post(name: .themeDidChange, object: theme)
    }
}

// MARK: - 持久化

enum ThemePersistence {
    private static let key = "app.theme"

    static func load() -> AppTheme {
        guard let raw = UserDefaults.standard.string(forKey: key),
              let t = AppTheme(rawValue: raw)
        else { return .red }
        return t
    }

    static func save(_ theme: AppTheme) {
        UserDefaults.standard.set(theme.rawValue, forKey: key)
    }
}

// MARK: - 通知

extension Notification.Name {
    /// 主题变化 —— AppKit 部分(VideoCardItem / VideoGridView)用来 reloadData()
    static let themeDidChange = Notification.Name("themeDidChange")
}
