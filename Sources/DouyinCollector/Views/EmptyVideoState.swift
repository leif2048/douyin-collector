import SwiftUI

/// 视频列表空状态
/// ─────────────────────────────────────────────────
/// 三种文案:全部空 / 筛选后空
struct EmptyVideoState: View {
    let filter: VideoListView.Filter
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.l) {
            heroIcon

            VStack(spacing: DS.Spacing.xs) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            if filter == .all {
                Button(action: onAdd) {
                    Label("添加视频", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, DS.Spacing.m)
                        .padding(.vertical, DS.Spacing.xs + 2)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DS.Spacing.xl)
    }

    private var heroIcon: some View {
        ZStack {
            Circle()
                .fill(DS.Palette.accent.opacity(0.06))
                .frame(width: 72, height: 72)
            Image(systemName: heroSymbol)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(DS.Palette.accent)
        }
    }

    private var heroSymbol: String {
        switch filter {
        case .all:        return "tray"
        case .downloaded: return "arrow.down.circle"
        case .transcribed: return "doc.text"
        case .pending:    return "clock"
        }
    }

    private var title: String {
        switch filter {
        case .all:        return "还没有视频"
        case .downloaded: return "没有已下载的视频"
        case .transcribed: return "没有已转写的视频"
        case .pending:    return "没有待下载的视频"
        }
    }

    private var subtitle: String {
        switch filter {
        case .all:
            return "点击右上 + 添加视频 URL\n或粘贴主页 URL 批量抓取"
        case .downloaded:
            return "切换到「全部」,选几条视频下载试试"
        case .transcribed:
            return "先下载视频,再生成文字稿"
        case .pending:
            return "切换到「全部」,选视频下载"
        }
    }
}
