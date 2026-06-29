import SwiftUI

/// 设置页 "外观" Tab —— 三色主题切换(经典红 / 浅灰白 / 酷炫黑)
/// ─────────────────────────────────────────────────
/// 设计参考网易云音乐"个性皮肤"页:三张色块 + 中央 logo + 激活态右下角 ✓。
/// 切换后立即生效 + 自动持久化(写 UserDefaults,见 ThemePersistence)。
struct AppearanceSettingsTab: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            header

            HStack(alignment: .top, spacing: DS.Spacing.l) {
                ForEach(AppTheme.allCases) { theme in
                    ThemeSwatch(
                        theme: theme,
                        isSelected: appState.theme == theme
                    ) {
                        appState.setTheme(theme)
                    }
                }
                Spacer(minLength: 0)
            }

            footer
        }
    }

    // MARK: - 子视图

    private var header: some View {
        HStack(spacing: DS.Spacing.s) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.s)
                    .fill(DS.Palette.brandPink.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(DS.Palette.brandPink)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("个性皮肤")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("点击切换主题,自动保存到下次启动")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
        }
    }

    private var footer: some View {
        Text("提示:错误 / 进行中等状态色保持红色不变,确保异常提示在任何主题下都清晰可见。")
            .font(.system(size: 11))
            .foregroundStyle(DS.Palette.textTertiary)
            .padding(.top, DS.Spacing.s)
    }
}

// MARK: - 单个主题卡片

private struct ThemeSwatch: View {
    let theme: AppTheme
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: DS.Spacing.s) {
                swatchCard
                labels
            }
        }
        .buttonStyle(.plain)
    }

    // 中央色块 + 中心 logo + 右下角 ✓ 徽标
    private var swatchCard: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: DS.Radius.l)
                .fill(theme.brand)
                .frame(width: 160, height: 96)
                .overlay(
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(theme.brandHeaderForeground.opacity(0.85))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.l)
                        .stroke(
                            isSelected ? DS.Palette.textPrimary : Color.clear,
                            lineWidth: 2
                        )
                )

            if isSelected {
                checkBadge
                    .padding(DS.Spacing.s)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(DS.Motion.fast, value: isSelected)
    }

    // 右下角白圆 ✓ 徽标
    private var checkBadge: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.15), radius: 2, x: 0, y: 1)
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.brand)
        }
    }

    private var labels: some View {
        VStack(spacing: 2) {
            Text(theme.title)
                .font(.system(size: 13,
                              weight: isSelected ? .semibold : .regular))
                .foregroundStyle(DS.Palette.textPrimary)
            Text(theme.subtitle)
                .font(.system(size: 10))
                .foregroundStyle(DS.Palette.textTertiary)
        }
    }
}
