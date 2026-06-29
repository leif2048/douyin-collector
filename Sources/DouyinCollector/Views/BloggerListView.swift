import SwiftUI
import SwiftData

/// 左侧栏 v3 —— 全局视图 + 博主列表
/// ─────────────────────────────────────────────────
/// 结构:
///   ┌─ 浏览 ───────────────┐
///   │ ▶ 全部视频      (156) │
///   │ ↓ 已下载        (89) │
///   │ 📄 已转写       (42) │
///   ├─ 所有博主 ────────────┤
///   │ 🟢 老番茄         182 │
///   │ 🟢 何同学         215 │
///   ├───────────────────────┤
///   │ [+ 添加博主]          │
///   └───────────────────────┘
struct BloggerListView: View {
    let bloggers: [Blogger]
    @Binding var selection: AppState.SidebarSelection?

    let onAdd: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Query(sort: [SortDescriptor(\Video.publishDate, order: .reverse)])
    private var allVideos: [Video]

    /// 待确认删除的博主 —— 非 nil 时弹确认对话框
    @State private var pendingDeleteBlogger: Blogger?
    /// 待确认"重新拉取全量"的博主
    @State private var pendingRefetchBlogger: Blogger?

    private var downloadedCount: Int { allVideos.filter { $0.isDownloaded }.count }
    private var transcribedCount: Int { allVideos.filter { $0.isTranscribed }.count }

    var body: some View {
        let _ = appState.theme
        // ZStack 让背景 Color.clear 充当"空白点击层":
        // 顶层 VStack 内的 List / 按钮都有自己的 onTapGesture,会优先捕获;
        // 没被任何子视图捕获的点击会穿透到 Color.clear,触发 deselect。
        // 之前直接 .onTapGesture on VStack 不工作 —— List 的空白区域也会吸收 hit test。
        ZStack(alignment: .top) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    selection = nil
                }

            VStack(spacing: 0) {
                List {
                Section {
                    globalRow(.globalAll, icon: "play.square.stack.fill", label: "全部视频", count: allVideos.count)
                    globalRow(.globalDownloaded, icon: "arrow.down.circle.fill", label: "已下载", count: downloadedCount)
                    globalRow(.globalTranscribed, icon: "doc.text.fill", label: "已转写", count: transcribedCount)
                }

                Section {
                    if bloggers.isEmpty {
                        emptyBloggerState
                    } else {
                        ForEach(bloggers) { blogger in
                            BloggerRow(
                                blogger: blogger,
                                isSelected: isBloggerSelected(blogger)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture { selection = .blogger(blogger) }
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .contextMenu {
                                Button("检查更新", systemImage: "arrow.triangle.2.circlepath") {
                                    Task { await appState.refreshBloggerVideos(for: blogger, context: modelContext) }
                                }
                                Button("重新拉取全量视频", systemImage: "arrow.clockwise") {
                                    pendingRefetchBlogger = blogger
                                }
                                Divider()
                                Button("在 Finder 中显示", systemImage: "folder") {
                                    NSWorkspace.shared.open(FileStorage.bloggerDirectory(blogger.nickname))
                                }
                                Divider()
                                Button("删除博主", systemImage: "trash", role: .destructive) {
                                    pendingDeleteBlogger = blogger
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("所有博主 (\(bloggers.count))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DS.Palette.textTertiary)
                            .textCase(nil)
                        Spacer()
                    }
                    .padding(.horizontal, DS.Spacing.s)
                    .padding(.bottom, DS.Spacing.xs)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onDeleteCommand {
                // Delete / Backspace 键 —— 当前选中的博主触发删除确认
                if case .blogger(let b) = selection {
                    pendingDeleteBlogger = b
                }
            }

            bottomBar
        }
        }
        .background(Color(red: 0.96, green: 0.96, blue: 0.97))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(DS.Palette.separator.opacity(0.6))
                .frame(width: 0.5)
        }
        // 博主删除确认对话框
        .confirmationDialog(
            pendingDeleteBlogger.map { "确定要删除「\($0.nickname)」?" } ?? "",
            isPresented: Binding(
                get: { pendingDeleteBlogger != nil },
                set: { if !$0 { pendingDeleteBlogger = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let b = pendingDeleteBlogger {
                let videoCount = b.videos.count
                Button("删除「\(b.nickname)」及 \(videoCount) 个视频记录", role: .destructive) {
                    performDelete(blogger: b)
                }
                Button("取消", role: .cancel) {
                    pendingDeleteBlogger = nil
                }
            }
        } message: {
            if let b = pendingDeleteBlogger {
                let videoCount = b.videos.count
                if videoCount > 0 {
                    Text("此操作会从数据库中移除该博主及其 \(videoCount) 个视频的记录。已下载的视频文件保留在本地。")
                } else {
                    Text("此操作会从数据库中移除该博主。")
                }
            }
        }
        // 重新拉取全量视频确认
        .confirmationDialog(
            pendingRefetchBlogger.map { "重新拉取「\($0.nickname)」的全量视频?" } ?? "",
            isPresented: Binding(
                get: { pendingRefetchBlogger != nil },
                set: { if !$0 { pendingRefetchBlogger = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let b = pendingRefetchBlogger {
                Button("重新拉取全量") {
                    performRefetch(blogger: b)
                }
                Button("取消", role: .cancel) {
                    pendingRefetchBlogger = nil
                }
            }
        } message: {
            if let b = pendingRefetchBlogger {
                Text("当前已有 \(b.videos.count) 个视频。重新拉取会从抖音获取完整列表,缺失的视频会补充入库,已有的会更新互动数据。已下载的文件不受影响。")
            }
        }
    }

    // MARK: - 全局行

    private func globalRow(_ sel: AppState.SidebarSelection, icon: String, label: String, count: Int) -> some View {
        let isSelected: Bool = {
            if case sel = selection { return true }
            return false
        }()
        return HStack(spacing: DS.Spacing.s) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? .white.opacity(0.20) : DS.Palette.brandPink.opacity(0.10))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : DS.Palette.brandPink)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? .white : DS.Palette.textPrimary)
                    .lineLimit(1)
                Text("\(count) 个视频")
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? .white.opacity(0.70) : DS.Palette.textTertiary)
            }

            Spacer(minLength: 4)
        }
        .padding(.vertical, DS.Spacing.xs + 2)
        .padding(.horizontal, DS.Spacing.s)
        .background(
            HStack {
                Spacer(minLength: 4)
                RoundedRectangle(cornerRadius: DS.Radius.m)
                    .fill(isSelected ? DS.Palette.brandPink : Color.clear)
                Spacer(minLength: 4)
            }
        )
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { selection = sel }
    }

    // MARK: - 博主行

    private func isBloggerSelected(_ blogger: Blogger) -> Bool {
        guard !appState.showSettings else { return false }
        if case .blogger(let b) = selection, b.secUid == blogger.secUid { return true }
        return false
    }

    private var emptyBloggerState: some View {
        HStack {
            Spacer()
            VStack(spacing: DS.Spacing.s) {
                Image(systemName: "person.crop.rectangle.badge.plus")
                    .font(.system(size: 28))
                    .foregroundStyle(DS.Palette.textTertiary)
                Text("还没有博主")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DS.Palette.textSecondary)
                Text("点击下方 + 添加")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(.vertical, DS.Spacing.xxl)
            Spacer()
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    // MARK: - 底部按钮

    private var bottomBar: some View {
        Button(action: onAdd) {
            Label("添加博主", systemImage: "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.s)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.m)
                .fill(DS.Palette.brandPink)
        )
        .keyboardShortcut("n", modifiers: [.command])
        .padding(DS.Spacing.s)
    }

    private func deleteBlogger(_ blogger: Blogger) {
        pendingDeleteBlogger = blogger
    }

    /// 确认后真正执行删除 —— @Relationship(.cascade) 自动级联删除 Video 记录
    private func performDelete(blogger: Blogger) {
        AppLog.ui.info("删除博主：\(blogger.nickname) (\(blogger.videos.count) 个视频)")
        modelContext.delete(blogger)
        try? modelContext.save()
        if case .blogger(let b) = selection, b.secUid == blogger.secUid {
            selection = nil
        }
        pendingDeleteBlogger = nil
    }

    /// 触发 forceFull 的全量拉取 —— 用于"以前只拉到部分视频,现在补齐"的场景
    private func performRefetch(blogger: Blogger) {
        pendingRefetchBlogger = nil
        Task {
            await appState.refreshBloggerVideos(for: blogger, context: modelContext, forceFull: true)
        }
    }
}

/// 单个博主行 v5 —— 网易云风格选中态(实色粉底 + 白字)
private struct BloggerRow: View {
    let blogger: Blogger
    let isSelected: Bool

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            if isSelected {
                InvertedAvatar(seed: blogger.nickname, size: 34)
            } else {
                AvatarView(url: blogger.avatarURL, size: 34, seed: blogger.nickname)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(blogger.nickname)
                        .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? .white : DS.Palette.textPrimary)
                        .lineLimit(1)
                    if blogger.videos.count >= 10 {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(isSelected ? .white : DS.Palette.brandCyan)
                    }
                }

                HStack(spacing: 4) {
                    Text("\(blogger.videos.count)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : DS.Palette.textSecondary)
                    Text("个视频")
                        .font(.system(size: 11))
                        .foregroundStyle(isSelected ? .white.opacity(0.70) : DS.Palette.textTertiary)
                    if let fetched = blogger.lastFetchedAt {
                        Text("·")
                            .font(.system(size: 11))
                            .foregroundStyle(isSelected ? .white.opacity(0.60) : DS.Palette.textTertiary)
                        Text(fetchedRelative(fetched))
                            .font(.system(size: 11))
                            .foregroundStyle(isSelected ? .white.opacity(0.70) : DS.Palette.textTertiary)
                    }
                }
                .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, DS.Spacing.xs + 2)
        .padding(.horizontal, DS.Spacing.s)
        .background(
            HStack {
                Spacer(minLength: 4)
                RoundedRectangle(cornerRadius: DS.Radius.m)
                    .fill(isSelected ? DS.Palette.brandPink : Color.clear)
                Spacer(minLength: 4)
            }
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText)
    }

    private var accessibilityLabelText: String {
        let selected = isSelected ? "已选中," : ""
        let verified = blogger.videos.count >= 10 ? ",已认证" : ""
        return "\(selected)\(blogger.nickname),\(blogger.videos.count) 个视频\(verified)"
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    private func fetchedRelative(_ date: Date) -> String {
        Self.relativeFormatter.localizedString(for: date, relativeTo: .now)
    }
}

/// 通用头像视图(优先网络 URL,失败回落到 GeneratedAvatar)
struct AvatarView: View {
    let url: String?
    let size: CGFloat
    var seed: String = ""

    var body: some View {
        ZStack {
            if let urlStr = url, !urlStr.isEmpty, let resolved = URL(string: urlStr) {
                AsyncImage(url: resolved) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .empty, .failure:
                        GeneratedAvatar(seed: seed.isEmpty ? urlStr : seed, size: size)
                    @unknown default:
                        GeneratedAvatar(seed: seed.isEmpty ? urlStr : seed, size: size)
                    }
                }
            } else {
                GeneratedAvatar(seed: seed, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .stroke(DS.Palette.separator.opacity(0.4), lineWidth: 0.5)
        )
    }
}

#Preview("博主列表(选中态)") {
    let schema = Schema([Blogger.self, Video.self, Transcript.self])
    let container = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let ctx = container.mainContext
    let b1 = Blogger(secUid: "1", nickname: "老番茄", avatarURL: nil)
    let b2 = Blogger(secUid: "2", nickname: "何同学", avatarURL: nil)
    let b3 = Blogger(secUid: "3", nickname: "影视飓风", avatarURL: nil)
    ctx.insert(b1); ctx.insert(b2); ctx.insert(b3)
    return BloggerListView(
        bloggers: [b1, b2, b3],
        selection: .constant(.blogger(b2)),
        onAdd: {}
    )
    .frame(width: 260, height: 480)
    .environment(AppState())
}
