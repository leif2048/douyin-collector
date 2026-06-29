import SwiftUI

/// 设置页 "任务维护" Tab
/// ─────────────────────────────────────────────────
/// 清理卡死的转写 / MD 任务 —— 适用场景:app 异常退出后,某些视频仍显示
/// 「转写中 / 排版中」但无实际进程在跑。点按钮把这类状态重置为 idle / none。
///
/// 与"工具 > 清理卡死的转写任务"菜单项等价。
struct MaintenanceSettingsTab: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @State private var isReaping = false

    var body: some View {
        let _ = appState.theme

        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            header

            actionCard

            descriptionCard
        }
    }

    // MARK: - 子视图

    private var header: some View {
        HStack(spacing: DS.Spacing.s) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.s)
                    .fill(DS.Palette.brandPink.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: "stethoscope")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(DS.Palette.brandPink)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("任务维护")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                Text("清理因 app 异常退出而卡住的任务状态")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Spacer()
        }
    }

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            HStack(spacing: DS.Spacing.s) {
                Button {
                    reapStale()
                } label: {
                    HStack(spacing: 4) {
                        if isReaping {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "trash")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(isReaping ? "清理中…" : "清理卡死的转写任务")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Spacing.m)
                    .padding(.vertical, DS.Spacing.s)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.m)
                        .fill(DS.Palette.brandPink)
                )
                .disabled(isReaping)
            }
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.m))
    }

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("什么是「卡死的任务」?")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.Palette.textSecondary)
            Text("当 app 在转写或 AI 排版过程中被强制退出(崩溃、⌘Q、断电),SwiftData 里的状态字段可能停留在「转写中 / 排版中」,但实际上没有进程在跑。下次启动时这些视频不会自动恢复,需要手动清理。")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("清理操作会:把 transcriptStatus=running 重置为 idle,把 markdownStatus=running 重置为 none。可以随时重新触发转写 / 排版。")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgRowHover, in: .rect(cornerRadius: DS.Radius.m))
    }

    // MARK: - 行为

    private func reapStale() {
        guard !isReaping else { return }
        isReaping = true
        defer { isReaping = false }

        let count = appState.reapStaleTranscripts(in: modelContext.container)
        if count > 0 {
            appState.bannerMessage = "已清理 \(count) 个卡死的转写任务"
        } else {
            appState.bannerMessage = "没有发现卡死的任务"
        }
    }
}
