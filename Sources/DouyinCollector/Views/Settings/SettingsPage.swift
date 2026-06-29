import SwiftUI

/// 设置主页(网易云风格分类页)
/// ─────────────────────────────────────────────────
/// 布局:
///   ┌─────────────────────────────┐
///   │ 设置                          │  ← SettingsHeader
///   │ 账号 环境 AI排版 关于         │  ← SettingsTabBar
///   │ ───                          │
///   │ [当前 Tab 内容,滚动]         │
///   └─────────────────────────────┘
///
/// 离开方式:用户点击侧栏任意博主时,ContentView 通过绑定 selectedBlogger 的变化
/// 关闭设置页(并 refreshEnv)。也可以再次点击顶部齿轮切换 Tab。
/// 设置页本身不提供 X/返回按钮 —— 跟侧栏/主区是平级页面,不是模态弹窗。
struct SettingsPage: View {
    @Environment(AppState.self) private var appState
    @State private var selectedTab: SettingsTab = .account

    var body: some View {
        // 显式建立 @Observable 依赖,让所有 DS.Palette.brandPink 调用点在切肤时重渲染
        let _ = appState.theme

        VStack(spacing: 0) {
            SettingsHeader()

            SettingsTabBar(selection: $selectedTab)

            Rectangle()
                .fill(DS.Palette.separator.opacity(0.5))
                .frame(height: 0.5)

            ScrollView {
                tabContent
                    .padding(.horizontal, DS.Spacing.xl)
                    .padding(.vertical, DS.Spacing.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(DS.Palette.bgWindow)
    }

    // MARK: - 当前 Tab 内容

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .account:     AccountSettingsTab()
        case .environment: EnvironmentSettingsTab()
        case .llm:         LLMSettingsTab()
        case .appearance:  AppearanceSettingsTab()
        case .maintenance: MaintenanceSettingsTab()
        case .about:       AboutSettingsTab()
        }
    }
}
