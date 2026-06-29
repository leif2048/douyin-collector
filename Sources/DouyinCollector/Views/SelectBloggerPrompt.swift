import SwiftUI

/// 主界面空状态 —— 替代默认 ContentUnavailableView
/// ─────────────────────────────────────────────────
/// 之前的"选择博主"误导用户(就是我自己被坑的那次)。
/// 现在:hero 图标 + 主标题 + 副标题 + 主操作按钮 + 次要提示。
struct SelectBloggerPrompt: View {
    let bloggerCount: Int
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.xl) {
            heroIcon

            VStack(spacing: DS.Spacing.s) {
                Text(bloggerCount > 0 ? "👈 点左侧博主" : "开始你的第一个博主")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Text(bloggerCount > 0
                     ? "或添加新的博主,开始采集"
                     : "粘贴抖音视频链接,自动识别博主并保存")
                    .font(.system(size: 13))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: DS.Spacing.s) {
                Button(action: onAdd) {
                    Label("添加博主", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.m)
                        .padding(.vertical, DS.Spacing.s)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m)
                        .fill(DS.Palette.brandPink)
                )
                .keyboardShortcut("n", modifiers: [.command])

                Text("⌘N")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.Palette.textTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: 4))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DS.Spacing.xxl)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(bloggerCount > 0 ? "主区域空状态,请选择左侧博主或添加新的" : "主区域空状态,添加你的第一个博主")
    }

    private var heroIcon: some View {
        ZStack {
            // 外圈青色光环(抖音双色调)
            Circle()
                .stroke(DS.Palette.brandCyan.opacity(0.4), lineWidth: 2)
                .frame(width: 128, height: 128)

            // 粉色实心
            Circle()
                .fill(DS.Palette.brandPink.opacity(0.10))
                .frame(width: 104, height: 104)

            // 内圈青色点缀
            Circle()
                .fill(DS.Palette.brandCyan.opacity(0.20))
                .frame(width: 76, height: 76)

            Image(systemName: "person.crop.rectangle.stack.fill")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(DS.Palette.brandPink)
        }
    }
}

#Preview("空状态(无博主)") {
    SelectBloggerPrompt(bloggerCount: 0, onAdd: {})
        .frame(width: 720, height: 480)
        .background(DS.Palette.bgWindow)
}

#Preview("空状态(已有博主)") {
    SelectBloggerPrompt(bloggerCount: 3, onAdd: {})
        .frame(width: 720, height: 480)
        .background(DS.Palette.bgWindow)
}
