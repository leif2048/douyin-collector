import SwiftUI

/// 顶部品牌通栏(网易云风格)
/// ─────────────────────────────────────────────────
/// 全宽品牌粉红 `#FE2C55`,带 logo + 全局搜索 + 添加按钮 + 设置。
/// 替代系统默认标题栏,作为整个 app 的视觉锚点。
///
/// 换肤支持:
/// - 背景渐变跟随 `appState.theme.brandHeaderBackground`
/// - 文字 / 图标 跟随 `theme.brandHeaderForeground`(浅灰白主题下翻成深色保可读)
/// - 半透明圆/搜索框背景跟随 `theme.brandHeaderRingFill`
struct TopBrandHeader: View {
    @Environment(AppState.self) private var appState

    @Binding var searchText: String
    let onAdd: () -> Void
    let onSettings: () -> Void
    /// 返回按钮是否激活。
    /// - true  : 有历史可回 / 已选博主 —— 可点
    /// - false : 无历史可回 —— 按钮常驻但变灰、不可点
    var canGoBack: Bool = false
    var onBack: (() -> Void)? = nil       // 点击返回上一级(清空博主选择)

    private var theme: AppTheme { appState.theme }

    var body: some View {
        HStack(spacing: DS.Spacing.l) {
            // 品牌标识
            HStack(spacing: DS.Spacing.s) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(theme.brandHeaderRingFill)
                        .frame(width: 28, height: 28)
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(theme.brandHeaderForeground)
                }
                Text("DouyinCollector")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.brandHeaderForeground)
            }

            Spacer(minLength: DS.Spacing.l)

            // 返回按钮 —— 永远在,无历史可回时变灰禁用
            // 紧贴搜索框左侧,点一下回上一个博主(浏览历史栈)
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(theme.brandHeaderForeground)
                        .frame(width: DS.BrandHeader.actionSize, height: DS.BrandHeader.actionSize)
                        .background(
                            Circle().fill(theme.brandHeaderRingFill)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canGoBack)
                .opacity(canGoBack ? 1.0 : 0.35)
                .help(canGoBack ? "返回上一个博主  (⌘[)" : "没有上一个博主可回")
                .keyboardShortcut("[", modifiers: [.command])
            }

            // 全局搜索(永远 active,从不置灰)
            HStack(spacing: DS.Spacing.s) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.brandHeaderForeground.opacity(0.85))
                TextField(
                    "",
                    text: $searchText,
                    prompt: Text("搜索博主或视频").foregroundStyle(theme.brandHeaderForeground.opacity(0.70))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(theme.brandHeaderForeground)
                .tint(theme.brandHeaderForeground)
            }
            .padding(.horizontal, DS.Spacing.m)
            .frame(width: DS.BrandHeader.searchWidth, height: 30)
            .background(theme.brandHeaderRingFill, in: .rect(cornerRadius: DS.Radius.m))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.m)
                    .stroke(theme.brandHeaderRingStroke, lineWidth: 0.5)
            )

            Spacer(minLength: DS.Spacing.l)

            // 右侧 actions(永远 active)
            HStack(spacing: DS.Spacing.s) {
                BrandButton(systemName: "plus", help: "添加博主", a11y: "添加博主(⌘N)") { onAdd() }
                BrandButton(systemName: "gearshape", help: "设置", a11y: "打开设置") { onSettings() }
            }
        }
        .padding(.horizontal, DS.Spacing.l)
        .frame(height: DS.BrandHeader.height)
        .background(theme.brandHeaderBackground)
        .overlay(alignment: .bottom) {
            // 底部分界线(黑色 10% 透明,在任何主题下都能产生轻微阴影感)
            Rectangle()
                .fill(Color.black.opacity(0.10))
                .frame(height: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("顶部品牌栏")
        .animation(DS.Motion.fast, value: canGoBack)
        .animation(DS.Motion.normal, value: appState.theme)
    }
}

private struct BrandButton: View {
    @Environment(AppState.self) private var appState

    let systemName: String
    let help: String
    var a11y: String? = nil
    let action: () -> Void

    private var theme: AppTheme { appState.theme }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.brandHeaderForeground)
                .frame(width: DS.BrandHeader.actionSize, height: DS.BrandHeader.actionSize)
                .background(
                    Circle().fill(theme.brandHeaderRingFill)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(a11y ?? help)
    }
}

#Preview {
    @Previewable @State var search = ""
    return VStack(spacing: 0) {
        TopBrandHeader(searchText: $search, onAdd: {}, onSettings: {},
                       canGoBack: true, onBack: {})
        Spacer()
    }
    .frame(width: 1000, height: 400)
    .environment(AppState())
}
