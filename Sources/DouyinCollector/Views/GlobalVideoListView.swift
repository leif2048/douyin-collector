import SwiftUI
import SwiftData

/// 全局视频列表:跨所有博主,按日期倒序,支持"全部/已下载/已转写"三种全局过滤器
/// 点击视频打开详情面板,与单博主 VideoListView 的交互一致
struct GlobalVideoListView: View {
    enum Filter: String, CaseIterable {
        case all          = "全部视频"
        case downloaded   = "已下载"
        case transcribed  = "已转写"
        var id: String { rawValue }
    }

    let filter: Filter
    @Binding var focusedVideo: Video?
    @Binding var selectedVideoIDs: Set<String>
    /// 是否处于勾选模式(由父级 ContentView 管理,与单博主列表共享)
    var selectionMode: Bool

    @Environment(\.modelContext) private var modelContext
    @State private var showAddSheet = false
    @State private var selectionModeLocal: Bool = false

    var body: some View {
        let all = allVideos
        let filtered = filterResults(all)

        VStack(spacing: 0) {
            // 顶部标题栏
            HStack(spacing: DS.Spacing.s) {
                HStack(spacing: DS.Spacing.s) {
                    Image(systemName: filter.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DS.Palette.brandPink)
                    Text(filter.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                }

                batchActionsMenu(filtered: filtered)
                Spacer()
                Text("\(filtered.count) 条")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .padding(.horizontal, DS.Spacing.l)
            .padding(.vertical, DS.Spacing.s)
            .background(DS.Palette.bgWindow)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(DS.Palette.separator.opacity(0.4))
                    .frame(height: 0.5)
            }

            if selectionModeLocal {
                selectionInfoBar(filtered: filtered)
            }

            if filtered.isEmpty {
                EmptyVideoState(filter: .all, onAdd: { showAddSheet = true })
            } else {
                VideoGridView(
                    videos: filtered,
                    selectedVideoIDs: $selectedVideoIDs,
                    selectionMode: selectionModeLocal,
                    onItemClick: { video in focusedVideo = video },
                    onEmptyClick: { focusedVideo = nil }
                )
                .background(DS.Palette.bgWindow)
            }
        }
        .animation(DS.Motion.fast, value: selectionModeLocal)
    }

    // MARK: - 数据

    private var allVideos: [Video] {
        let descriptor = FetchDescriptor<Video>(
            sortBy: [SortDescriptor(\.publishDate, order: .reverse)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    private func filterResults(_ all: [Video]) -> [Video] {
        switch filter {
        case .all:          return all
        case .downloaded:   return all.filter { $0.isDownloaded }
        case .transcribed:  return all.filter { $0.isTranscribed }
        }
    }

    // MARK: - 批量操作(复用单博主列表的 batchActionsMenu 风格)

    private func batchActionsMenu(filtered: [Video]) -> some View {
        if selectionModeLocal && !selectedVideoIDs.isEmpty {
            Menu {
                Button {
                    Task { await batchDownload(filtered) }
                } label: {
                    Label("下载选中视频 (\(pendingCount(in: filtered, where: { !$0.isDownloaded })))",
                          systemImage: "arrow.down.circle")
                }
                .disabled(pendingCount(in: filtered, where: { !$0.isDownloaded }) == 0)
                Button {
                    Task { await batchTranscribe(filtered) }
                } label: {
                    Label("转写选中视频 (\(pendingCount(in: filtered, where: { $0.isDownloaded && !$0.isTranscribed })))",
                          systemImage: "doc.text")
                }
                .disabled(pendingCount(in: filtered, where: { $0.isDownloaded && !$0.isTranscribed }) == 0)
                Divider()
                Button { exitSelection() } label: {
                    Label("退出勾选模式", systemImage: "xmark.circle")
                }
            } label: {
                batchLabel("操作 \(selectedVideoIDs.count) 项", highlighted: true, chevron: true)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .eraseToAny()
        } else {
            Button {
                if selectionModeLocal { exitSelection() }
                else { selectionModeLocal = true; focusedVideo = nil }
            } label: {
                batchLabel(selectionModeLocal ? "退出勾选" : "批量操作",
                           highlighted: selectionModeLocal, chevron: false)
            }
            .buttonStyle(.plain)
            .eraseToAny()
        }
    }

    private func batchLabel(_ text: String, highlighted: Bool, chevron: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "checklist").font(.system(size: 11, weight: .semibold))
            Text(text).font(.system(size: 12, weight: .semibold))
            if chevron { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
        }
        .foregroundStyle(highlighted ? .white : DS.Palette.textSecondary)
        .padding(.horizontal, DS.Spacing.s + 2)
        .padding(.vertical, DS.Spacing.xs + 1)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.s)
                .fill(highlighted ? DS.Palette.brandPink : DS.Palette.separator.opacity(0.18))
        )
    }

    private func selectionInfoBar(filtered: [Video]) -> some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DS.Palette.brandPink)
            if selectedVideoIDs.isEmpty {
                Text("勾选模式 · 点击视频卡片进行选择")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
            } else {
                Text("已选 \(selectedVideoIDs.count) 项")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
            }
            Spacer()
            if !selectedVideoIDs.isEmpty {
                Button { Task { await batchDownload(filtered) } } label: {
                    inlineBtn("arrow.down.circle.fill", "下载 \(pendingCount(in: filtered, where: { !$0.isDownloaded }))",
                              enabled: pendingCount(in: filtered, where: { !$0.isDownloaded }) > 0, color: DS.Palette.brandPink)
                }.buttonStyle(.plain).disabled(pendingCount(in: filtered, where: { !$0.isDownloaded }) == 0)
                Button { Task { await batchTranscribe(filtered) } } label: {
                    inlineBtn("doc.text.fill", "转写 \(pendingCount(in: filtered, where: { $0.isDownloaded && !$0.isTranscribed }))",
                              enabled: pendingCount(in: filtered, where: { $0.isDownloaded && !$0.isTranscribed }) > 0, color: DS.Palette.statusSuccess)
                }.buttonStyle(.plain).disabled(pendingCount(in: filtered, where: { $0.isDownloaded && !$0.isTranscribed }) == 0)
            }
            Button { exitSelection() } label: {
                HStack(spacing: 3) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                    Text("退出勾选").font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(DS.Palette.textSecondary)
                .padding(.horizontal, DS.Spacing.s).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: DS.Radius.s).stroke(DS.Palette.separator, lineWidth: 0.5))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.l)
        .padding(.vertical, DS.Spacing.xs + 2)
        .background(DS.Palette.brandPinkTint)
        .overlay(alignment: .bottom) { Rectangle().fill(DS.Palette.brandPink.opacity(0.20)).frame(height: 0.5) }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func inlineBtn(_ icon: String, _ text: String, enabled: Bool, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.s).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: DS.Radius.s).fill(enabled ? color : color.opacity(0.35)))
    }

    private func exitSelection() {
        selectionModeLocal = false
        selectedVideoIDs.removeAll()
    }

    private func pendingCount(in videos: [Video], where predicate: (Video) -> Bool) -> Int {
        let ids = selectedVideoIDs
        return videos.filter { ids.contains($0.awemeId) && predicate($0) }.count
    }

    private func batchDownload(_ videos: [Video]) async {
        let ids = selectedVideoIDs
        for v in videos where ids.contains(v.awemeId) && !v.isDownloaded {
            await DownloadCoordinator.shared.enqueue(video: v, context: modelContext)
        }
    }

    private func batchTranscribe(_ videos: [Video]) async {
        let ids = selectedVideoIDs
        for v in videos where ids.contains(v.awemeId) && v.isDownloaded && !v.isTranscribed {
            await TranscriptionCoordinator.shared.transcribe(video: v, context: modelContext)
        }
    }
}

private extension GlobalVideoListView.Filter {
    var icon: String {
        switch self {
        case .all:          return "play.rectangle"
        case .downloaded:   return "arrow.down.circle"
        case .transcribed:  return "doc.text"
        }
    }
}

/// 帮助 SwiftUI 条件分支返回统一类型
private extension View {
    func eraseToAny() -> AnyView { AnyView(self) }
}
