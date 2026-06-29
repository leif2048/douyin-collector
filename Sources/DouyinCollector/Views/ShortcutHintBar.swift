import SwiftUI

/// 顶部快捷键提示条
/// ─────────────────────────────────────────────────
/// 放置在 Toolbar 中间,告诉用户当前可用快捷键。
/// 没有快捷键的时候灰掉(灰态),不要显示。
struct ShortcutHintBar: View {
    let hasBlogger: Bool
    let hasVideo: Bool

    var body: some View {
        HStack(spacing: DS.Spacing.m) {
            Hint(key: "⌘N", label: "添加", enabled: true)
            Hint(key: "⌘F", label: "搜索", enabled: hasBlogger)
            Hint(key: "⌘D", label: "下载", enabled: hasVideo)
            Hint(key: "⌘T", label: "转写", enabled: hasVideo)
            Hint(key: "⌘I", label: "检查器", enabled: hasVideo)
            Hint(key: "Space", label: "预览", enabled: hasVideo)
        }
        .font(.system(size: 11))
    }
}

private struct Hint: View {
    let key: String
    let label: String
    let enabled: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(enabled ? DS.Palette.textPrimary : DS.Palette.textTertiary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(enabled ? DS.Palette.textPrimary.opacity(0.06) : DS.Palette.textPrimary.opacity(0.03))
                )
            Text(label)
                .foregroundStyle(enabled ? DS.Palette.textSecondary : DS.Palette.textTertiary)
        }
    }
}

#Preview {
    ShortcutHintBar(hasBlogger: true, hasVideo: true)
        .padding()
        .background(DS.Palette.bgWindow)
}
