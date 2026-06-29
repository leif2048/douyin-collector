import SwiftUI

/// 设置页顶部的 "设置" 标题
/// ─────────────────────────────────────────────────
/// 不再提供关闭按钮 —— 用户通过点击侧栏博主(或顶部品牌红头的齿轮再次打开
/// 并切换 Tab)来"自然离开"设置页。删掉 X 后设置页与博主列表的关系更平等,
/// 符合网易云风格"Tab 切换"而非"弹窗关闭"的心智模型。
struct SettingsHeader: View {
    var body: some View {
        HStack {
            Text("设置")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)

            Spacer()
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.top, DS.Spacing.xl)
        .padding(.bottom, DS.Spacing.m)
    }
}
