import SwiftUI

/// 顶部横排 Tab 栏(网易云音乐设置页风格)
/// ─────────────────────────────────────────────────
/// - 选中态:文字加粗 + 主色,底部红色下划线
/// - 下划线宽度跟随当前 Tab 文字宽度,用 matchedGeometryEffect 自动插值 x/width
/// - isSource: tab == selection 保证只有活动 Tab 拥有 underline geometry,避免 stale source 警告
struct SettingsTabBar: View {
    @Binding var selection: SettingsTab
    @Namespace private var underlineNS

    var body: some View {
        HStack(spacing: DS.Spacing.xl) {
            ForEach(SettingsTab.allCases) { tab in
                tabButton(tab)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.xl)
    }

    @ViewBuilder
    private func tabButton(_ tab: SettingsTab) -> some View {
        let isSelected = tab == selection

        Button {
            withAnimation(DS.Motion.spring) {
                selection = tab
            }
        } label: {
            VStack(spacing: DS.Spacing.s) {
                Text(tab.title)
                    .font(.system(size: 14,
                                  weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected
                                     ? DS.Palette.textPrimary
                                     : DS.Palette.textSecondary)
                    .padding(.horizontal, DS.Spacing.xxs)
                    .padding(.top, DS.Spacing.s)

                // 下划线 —— 只有活动 Tab 真的画出颜色;其他 Tab 占同样高度的透明
                // Rectangle 维持垂直布局稳定。
                Group {
                    if isSelected {
                        Rectangle()
                            .fill(DS.Palette.brandPink)
                            .matchedGeometryEffect(id: "underline",
                                                   in: underlineNS,
                                                   isSource: true)
                    } else {
                        Rectangle().fill(.clear)
                    }
                }
                .frame(height: 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
