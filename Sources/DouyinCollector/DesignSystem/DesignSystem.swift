import SwiftUI

/// DouyinCollector 设计系统 (Design System)
/// ─────────────────────────────────────────────────
/// 所有视觉 token 的单一来源。任何 view 禁止散落 magic number，
/// 必须通过 `DS.Spacing.l` / `DS.Palette.statusSuccess` 等常量引用。
///
/// 命名规则：语义化优先于字面化。
/// - ✅ `DS.Palette.statusDanger`（语义：危险态）
/// - ❌ `DS.Palette.red`（字面：容易被复制粘贴滥用）
enum DS {

    // MARK: - Spacing 间距

    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs:  CGFloat = 4
        static let s:   CGFloat = 8
        static let m:   CGFloat = 12
        static let l:   CGFloat = 16
        static let xl:  CGFloat = 24
        static let xxl: CGFloat = 32
    }

    // MARK: - Radius 圆角

    enum Radius {
        static let s: CGFloat = 4   // chip, 行内缩略图
        static let m: CGFloat = 8   // 按钮, 输入框
        static let l: CGFloat = 12  // 抽屉, 模态, 大卡片
    }

    // MARK: - Typography 字号

    enum Typography {
        /// 列表行标题 —— semibold,仿抖音
        static let title   = Font.system(size: 13, weight: .semibold)
        /// 元数据 / 副文本
        static let body    = Font.system(size: 12)
        /// 状态徽标 / 提示
        static let caption = Font.system(size: 11, weight: .medium)
        /// 文字稿 / 数字等宽
        static let mono    = Font.system(size: 12, design: .monospaced)
        /// 数字等宽（数字专用）
        static let monoDigit = Font.system(size: 12, weight: .regular, design: .monospaced)
        /// 数字等宽加粗（统计数 / 计数）
        static let monoDigitBold = Font.system(size: 12, weight: .semibold, design: .monospaced)
    }

    // MARK: - Row 列表行规约

    enum Row {
        /// 单行高度 —— 紧凑,但封面足够有视觉权重
        static let height: CGFloat = 56
        /// 缩略图尺寸 —— 16:9,封面是视觉主角
        static let thumbSize: CGSize = .init(width: 80, height: 48)
        /// 行内边距
        static let inset = EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        /// 选中态左侧 accent bar 宽度
        static let selectedBar: CGFloat = 3
        /// Hover 时右侧操作区宽度
        static let hoverActionWidth: CGFloat = 80
    }

    // MARK: - Card 卡片规约(网易云风格)

    enum Card {
        /// 卡片宽度 —— 单卡目标宽度
        static let width: CGFloat = 220
        /// 卡片间距
        static let spacing: CGFloat = 20
        /// 卡片圆角
        static let radius: CGFloat = 10
        /// 封面比例 3:4(适配 9:16 抖音封面)
        static let coverAspect: CGFloat = 3.0 / 4.0
        /// 卡片 padding
        static let inset: CGFloat = 8
    }

    // MARK: - BrandHeader 顶部品牌条(网易云风格)

    enum BrandHeader {
        static let height: CGFloat = 52
        static let searchWidth: CGFloat = 320
        static let actionSize: CGFloat = 28
    }

    // MARK: - Palette 调色板(网易云/抖音 desktop 风格)

    enum Palette {
        // ─── 背景层级 ────────────────────────────────
        /// 窗口主背景(内容区)
        static let bgWindow      = Color(nsColor: .windowBackgroundColor)
        /// 行内 hover / 二级底色
        static let bgRow         = Color(nsColor: .controlBackgroundColor)
        static let bgRowHover    = Color.primary.opacity(0.04)
        /// 行内选中(在内容区使用) —— 反应式,跟随 brandPink
        static var bgRowSelected: Color { brandPink.opacity(0.08) }

        /// ─── 侧栏专用(深色,网易云范式)──────────────
        /// 浅色模式:深灰
        static let bgSidebar     = Color(red: 0.12, green: 0.12, blue: 0.14)  // #1F1F23
        /// 浅色模式:hover 一档提亮
        static let bgSidebarHover = Color(red: 0.18, green: 0.18, blue: 0.21)
        /// 浅色模式:选中态(粉红 tint) —— 反应式,跟随 brandPink
        static var bgSidebarSelected: Color { brandPink.opacity(0.18) }
        /// 侧栏分隔线(右侧 1px 暗线)
        static let borderSidebar = Color.white.opacity(0.08)

        /// 内容区工具条/筛选条底色(刻意用 bgWindow 区分)
        static let bgElevated    = Color(nsColor: .windowBackgroundColor)

        // ─── 文本层级 ────────────────────────────────
        /// 内容区主文字
        static let textPrimary   = Color.primary
        static let textSecondary = Color.secondary
        static let textTertiary  = Color.secondary.opacity(0.65)

        /// ─── 侧栏文字(深色背景专用)──────────────
        static let textOnDark          = Color.white.opacity(0.92)
        static let textOnDarkSecondary = Color.white.opacity(0.62)
        static let textOnDarkTertiary  = Color.white.opacity(0.40)

        // ─── 分隔线 ────────────────────────────────
        static let separator     = Color(nsColor: .separatorColor)

        // ─── 状态语义色 ────────────────────────────
        // statusDanger / statusRunning 锁定字面红,**不**跟随主题切换。
        // 错误 / 进行中是语义信息,黑色主题下也应保持"红=异常"的认知一致性。
        static let statusIdle     = Color.secondary.opacity(0.40)
        static let statusSuccess  = Color(red: 0.15, green: 0.78, blue: 0.42)
        static let statusWarning  = Color(red: 1.00, green: 0.72, blue: 0.10)
        static let statusDanger   = Color(red: 0.996, green: 0.173, blue: 0.333)
        static let statusRunning  = Color(red: 0.996, green: 0.173, blue: 0.333)

        // ─── 抖音品牌色(反应式,跟随 AppTheme)─────────────────────────────
        /// 主品牌色 —— 跟随 ThemeRuntime.shared.current(经典红/浅灰白/酷炫黑)。
        /// 历史名"brandPink"保留以兼容 ~70 处调用点;实际值由当前主题决定。
        static var brandPink: Color { ThemeRuntime.shared.current.brand }
        /// 抖音青蓝 #25F4EE —— 装饰用 secondary accent(FirstRunGuide 等),不随主题变
        static let brandCyan      = Color(red: 0.145, green: 0.957, blue: 0.933)
        /// 品牌色 10% 透明 tint
        static var brandPinkTint: Color { brandPink.opacity(0.10) }
        /// 应用强调色别名 —— 等同 brandPink
        static var accent: Color { brandPink }
    }

    // MARK: - Animation 动效（Reduce Motion 时由调用方退化）

    enum Motion {
        static let fast    = Animation.easeInOut(duration: 0.15)
        static let normal  = Animation.easeInOut(duration: 0.25)
        static let spring  = Animation.spring(response: 0.30, dampingFraction: 0.75)
    }
}
