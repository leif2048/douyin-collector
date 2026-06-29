import SwiftUI

/// 设置页 "环境状态" Tab —— yt-dlp / ffmpeg / whisper.cpp / 模型
/// ─────────────────────────────────────────────────
/// 与原 SettingsView 的环境块逻辑等价:
/// - 4 个 StatusRow
/// - 缺模型时显示下载卡片
/// - 错误提示
/// 改进:刷新按钮直接走 appState.refreshEnv(),让侧边栏 / 首次引导也同步更新。
struct EnvironmentSettingsTab: View {
    @Environment(AppState.self) private var appState
    @State private var isDownloading = false
    @State private var downloadProgress: Double = 0
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            header

            // 状态列表
            VStack(spacing: DS.Spacing.s) {
                StatusRow(name: "yt-dlp",
                          ok: appState.envStatus.ytDlpAvailable,
                          detail: appState.envStatus.ytDlpPath)
                StatusRow(name: "ffmpeg",
                          ok: appState.envStatus.ffmpegAvailable,
                          detail: appState.envStatus.ffmpegPath ?? "未安装")
                StatusRow(name: "whisper.cpp",
                          ok: appState.envStatus.whisperBinaryAvailable,
                          detail: appState.envStatus.whisperBinaryPath)
                StatusRow(name: "Whisper 模型 (medium)",
                          ok: appState.envStatus.modelAvailable,
                          detail: appState.envStatus.modelPath)
            }

            if !appState.envStatus.modelAvailable {
                modelDownloadCard
            }

            if let err = errorMessage {
                errorBanner(err)
            }
        }
    }

    // MARK: - 子视图

    private var header: some View {
        HStack(spacing: DS.Spacing.s) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.s)
                    .fill(DS.Palette.brandPink.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(DS.Palette.brandPink)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("环境状态")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("首次使用需要准备以下依赖")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
            Button {
                appState.refreshEnv()
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.brandPink)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.xs + 2)
            }
            .buttonStyle(.plain)
            .background(DS.Palette.bgRow, in: .rect(cornerRadius: DS.Radius.s))
            .help("重新检查环境")
        }
    }

    private var modelDownloadCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(spacing: DS.Spacing.s) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(DS.Palette.brandPink)
                Text("首次使用需要下载 Whisper 模型 (~1.5GB)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.textPrimary)
            }

            if isDownloading {
                ProgressView(value: downloadProgress) {
                    Text("下载中… \(Int(downloadProgress * 100))%")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.Palette.textPrimary)
                }
                .tint(DS.Palette.brandPink)
            } else {
                Button {
                    Task { await downloadModel() }
                } label: {
                    Label("下载 Whisper 模型", systemImage: "arrow.down.to.line")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Spacing.m)
                        .padding(.vertical, DS.Spacing.s)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m)
                        .fill(DS.Palette.brandPink)
                )
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.brandPink.opacity(0.06), in: .rect(cornerRadius: DS.Radius.m))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.m)
                .stroke(DS.Palette.brandPink.opacity(0.20), lineWidth: 0.5)
        )
    }

    private func errorBanner(_ err: String) -> some View {
        Text(err)
            .font(.system(size: 11))
            .foregroundStyle(DS.Palette.brandPink)
            .padding(.horizontal, DS.Spacing.s + 2)
            .padding(.vertical, DS.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.brandPink.opacity(0.08), in: .rect(cornerRadius: DS.Radius.s))
    }

    // MARK: - 行为

    private func downloadModel() async {
        isDownloading = true
        downloadProgress = 0
        errorMessage = nil
        defer { isDownloading = false }

        do {
            try await WhisperService.downloadModel { p in
                Task { @MainActor in downloadProgress = p }
            }
            appState.refreshEnv()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 状态行

private struct StatusRow: View {
    let name: String
    let ok: Bool
    let detail: String

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            ZStack {
                Circle()
                    .fill(ok ? DS.Palette.statusSuccess.opacity(0.15)
                             : DS.Palette.brandPink.opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: ok ? "checkmark" : "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ok ? DS.Palette.statusSuccess : DS.Palette.brandPink)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, DS.Spacing.s + 2)
        .padding(.vertical, DS.Spacing.s)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.s))
    }
}
