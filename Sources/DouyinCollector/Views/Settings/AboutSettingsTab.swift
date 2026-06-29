import SwiftUI

/// 设置页 "关于" Tab —— 版本信息 + 手动安装指引
/// ─────────────────────────────────────────────────
/// 版本号读 Info.plist 的 CFBundleShortVersionString,缺失时回退 "–"。
struct AboutSettingsTab: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            appInfoCard
            manualInstallCard
        }
    }

    // MARK: - 子视图

    private var appInfoCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(spacing: DS.Spacing.s) {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.m)
                        .fill(DS.Palette.brandPink.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(DS.Palette.brandPink)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("DouyinCollector")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text("版本 \(versionString) (Build \(buildString))")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                Spacer()
            }

            Text("抖音博主视频收藏 / 转写 / AI 排版,本地优先,数据全在你的电脑上。")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.m))
    }

    private var manualInstallCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("手动安装指引")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DS.Palette.textTertiary)
                .textCase(.uppercase)

            Text("yt-dlp:")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DS.Palette.textSecondary)
            Text("curl -L https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos -o ~/Library/Application\\ Support/DouyinCollector/yt-dlp && chmod +x $_")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DS.Palette.textSecondary)
                .textSelection(.enabled)

            Text("whisper.cpp:")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.top, DS.Spacing.xs)
            Text("brew install whisper-cpp  # 或从 github.com/ggerganov/whisper.cpp 编译")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DS.Palette.textSecondary)
                .textSelection(.enabled)

            Text("ffmpeg:")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.top, DS.Spacing.xs)
            Text("brew install ffmpeg")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DS.Palette.textSecondary)
                .textSelection(.enabled)
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.m))
    }

    // MARK: - 衍生

    private var versionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
    }

    private var buildString: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"
    }
}
