import SwiftUI
import SwiftData

/// 底部状态栏(网易云 player bar 风格)
/// ─────────────────────────────────────────────────
/// 当有活跃下载/转写任务时,显示在窗口底部:
/// - mini 封面 + 视频标题 + 进度条 + 百分比 + 取消按钮
/// 空闲时自动隐藏,不影响布局。
struct BottomStatusBar: View {
    @Query(
        sort: [SortDescriptor(\Video.downloadProgress, order: .reverse)]
    )
    private var allVideos: [Video]

    /// 活跃下载(过滤在 Swift 侧;#Predicate 不支持 enum key path)
    private var activeDownloads: [Video] {
        allVideos.filter { $0.downloadStatus == .downloading }
    }

    /// 活跃转写
    private var activeTranscribes: [Video] {
        allVideos.filter { $0.transcriptStatus == .running }
    }

    /// 当前展示的任务(下载优先于转写)
    private var currentTask: (video: Video, kind: Kind)? {
        if let v = activeDownloads.first { return (v, .download) }
        if let v = activeTranscribes.first { return (v, .transcribe) }
        return nil
    }

    enum Kind {
        case download, transcribe

        var label: String {
            switch self {
            case .download:  return "下载中"
            case .transcribe: return "转写中"
            }
        }

        var icon: String {
            switch self {
            case .download:  return "arrow.down.circle.fill"
            case .transcribe: return "doc.text.fill"
            }
        }

        func progress(for video: Video) -> Double {
            switch self {
            case .download:  return video.downloadProgress
            case .transcribe: return video.transcriptProgress
            }
        }
    }

    var body: some View {
        if let task = currentTask {
            content(for: task.video, kind: task.kind)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func content(for video: Video, kind: Kind) -> some View {
        HStack(spacing: DS.Spacing.m) {
            miniCover(video: video)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: kind.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.Palette.brandPink)
                    Text(kind.label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.Palette.brandPink)
                }

                Text(cleanTitle(video.title))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ProgressView(value: kind.progress(for: video))
                .progressViewStyle(.linear)
                .tint(DS.Palette.brandPink)
                .frame(width: 200)

            Text("\(Int(kind.progress(for: video) * 100))%")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, DS.Spacing.l)
        .padding(.vertical, DS.Spacing.s)
        .background(.bar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(DS.Palette.separator.opacity(0.5))
                .frame(height: 0.5)
        }
    }

    private func miniCover(video: Video) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.s)
                .fill(Color.black.opacity(0.06))
            AsyncImage(url: video.coverURL.flatMap(URL.init)) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFit()
                }
            }
            .clipShape(.rect(cornerRadius: DS.Radius.s))
        }
        .frame(width: 32, height: 24)
    }

    private func cleanTitle(_ raw: String) -> String {
        if let r = raw.range(of: " #") { return String(raw[..<r.lowerBound]) }
        if raw.hasSuffix("#") { return String(raw.dropLast()) }
        return raw
    }
}
