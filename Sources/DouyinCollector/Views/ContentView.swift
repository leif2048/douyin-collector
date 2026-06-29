import SwiftUI
import SwiftData

/// 主界面 v4(彻底重构:Inspector → Sheet + Snapshot)
/// ─────────────────────────────────────────────────
/// 关键改动:
/// - `.inspector(isPresented:)` → `.sheet(item:)`,用更成熟的 sheet API
/// - VideoDetailView 接收 `VideoSnapshot`(不可变值类型),**完全不订阅 SwiftData**
/// - sheet 内容用 LazyVStack + ImageCache,首屏渲染极快
///
/// 布局:垂直方向 [顶部品牌红头] + [2 栏 Sidebar + Content] + [底部状态栏] + [按需 Sheet]
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Query(sort: \Blogger.addedAt, order: .reverse) private var bloggers: [Blogger]

    @State private var selectedVideo: Video?
    @State private var selectedVideoIDs: Set<String> = []
    @State private var showAddSheet = false
    @State private var searchText: String = ""
    /// Sheet 显示用 —— 不可变 snapshot,避开 SwiftData 观察
    @State private var sheetSnapshot: VideoSnapshot?

    // MARK: - 派生状态

    /// 当前博主(从 navStack 派生,不再手动维护)
    private var selectedBlogger: Blogger? {
        if case .blogger(let secUid) = appState.navStack.last {
            return bloggers.first { $0.secUid == secUid }
        }
        return nil
    }

    /// 当前所在的全局视图类型
    private enum CurrentView {
        case root
        case settings
        case global(GlobalVideoListView.Filter)
        case blogger(Blogger)
    }

    private var currentView: CurrentView {
        if appState.showSettings { return .settings }
        switch appState.navStack.last {
        case .globalAll:          return .global(.all)
        case .globalDownloaded:   return .global(.downloaded)
        case .globalTranscribed:  return .global(.transcribed)
        case .blogger(let secUid):
            if let b = bloggers.first(where: { $0.secUid == secUid }) { return .blogger(b) }
            return .root
        case .settings, nil:      return .root
        }
    }

    /// 侧栏选中项(从 navStack 派生)
    private var sidebarSelection: AppState.SidebarSelection? {
        if case .blogger(let secUid) = appState.navStack.last,
           let b = bloggers.first(where: { $0.secUid == secUid }) {
            return .blogger(b)
        }
        switch appState.navStack.last {
        case .globalAll:          return .globalAll
        case .globalDownloaded:   return .globalDownloaded
        case .globalTranscribed:  return .globalTranscribed
        default:                  return nil
        }
    }

    var body: some View {
        let _ = appState.theme
        VStack(spacing: 0) {
            TopBrandHeader(
                searchText: $searchText,
                onAdd: { showAddSheet = true },
                onSettings: { appState.openSettings() },
                canGoBack: appState.canGoBack,
                onBack: goBack
            )

            // 锚定进度条:刷新博主视频/元数据时显示,与 BloggerAddView 风格一致
            if appState.refreshProgress.isActive {
                RefreshProgressBar(progress: appState.refreshProgress)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            HStack(spacing: 0) {
                BloggerListView(
                    bloggers: bloggers,
                    selection: Binding(
                        get: { sidebarSelection },
                        set: { new in
                            guard let new else { return }
                            switch new {
                            case .globalAll:
                                appState.navigateToGlobal(.globalAll)
                            case .globalDownloaded:
                                appState.navigateToGlobal(.globalDownloaded)
                            case .globalTranscribed:
                                appState.navigateToGlobal(.globalTranscribed)
                            case .blogger(let b):
                                appState.navigate(
                                    toBlogger: b.secUid,
                                    fromSettings: appState.showSettings
                                )
                            }
                        }
                    ),
                    onAdd: { showAddSheet = true }
                )
                .frame(width: 260)

                Rectangle()
                    .fill(DS.Palette.separator.opacity(0.6))
                    .frame(width: 0.5)

                ZStack(alignment: .trailing) {
                    Group {
                        if appState.showSettings {
                            SettingsPage()
                                .transition(.opacity)
                        } else {
                            mainContent
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(DS.Motion.normal, value: appState.showSettings)

                    if let snapshot = sheetSnapshot, !appState.showSettings {
                        VideoDetailPanel(
                            snapshot: snapshot,
                            onClose: { sheetSnapshot = nil }
                        )
                        .frame(width: 460)
                        .frame(maxHeight: .infinity)
                        .background(DS.Palette.bgWindow)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(DS.Palette.separator.opacity(0.6))
                                .frame(width: 0.5)
                        }
                        .shadow(color: .black.opacity(0.10), radius: 12, x: -4, y: 0)
                        .transition(.move(edge: .trailing))
                    }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: sheetSnapshot != nil)
            .tint(DS.Palette.brandPink)

            BottomStatusBar()
        }
        .onChange(of: selectedVideo?.awemeId) { _, newID in
            if let id = newID, let video = selectedVideo {
                if sheetSnapshot?.id == id {
                    sheetSnapshot = nil
                } else {
                    sheetSnapshot = VideoSnapshot(from: video)
                }
            } else {
                sheetSnapshot = nil
            }
        }
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbarBackground(DS.Palette.brandPink, for: .windowToolbar)
        .toolbarColorScheme(.dark, for: .windowToolbar)
        .sheet(isPresented: $showAddSheet) { BloggerAddView() }
        .background(DS.Palette.bgWindow)
        .onReceive(NotificationCenter.default.publisher(for: .toggleInspector)) { _ in
            guard let video = selectedVideo else { return }
            sheetSnapshot = VideoSnapshot(from: video)
        }
        .onReceive(NotificationCenter.default.publisher(for: .addVideoRequested)) { _ in
            showAddSheet = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .openCookieSettings)) { _ in
            appState.openSettings()
        }
        .onReceive(NotificationCenter.default.publisher(for: .refreshAllRequested)) { _ in
            guard let blogger = selectedBlogger else {
                appState.bannerMessage = "请先在左侧选择一个博主"
                return
            }
            Task { await appState.refreshAllMetadata(for: blogger, context: modelContext) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .selectAllRequested)) { _ in
            selectAllVideos()
        }
        .overlay(alignment: .top) {
            if let msg = appState.bannerMessage {
                BannerView(message: msg) { appState.bannerMessage = nil }
                    .padding(.top, DS.Spacing.s + DS.BrandHeader.height)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.bannerMessage)
    }

    // MARK: - 主内容

    private func goBack() {
        guard appState.canGoBack else { return }

        while true {
            guard let entry = appState.popToPreviousEntry() else {
                return  // 栈空 → 根(selectBloggerPrompt)
            }

            switch entry {
            case .blogger(let secUid):
                if bloggers.first(where: { $0.secUid == secUid }) != nil { return }
                // 博主被删,继续弹栈找下一个有效 entry
            case .settings, .globalAll, .globalDownloaded, .globalTranscribed:
                return  // 全局/设置 → 直接显示(showSettings 由 navStack 派生)
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        ZStack {
            DS.Palette.bgWindow.ignoresSafeArea()

            switch currentView {
            case .settings:
                EmptyView() // handled by outer group
            case .global(let filter):
                GlobalVideoListView(
                    filter: filter,
                    focusedVideo: $selectedVideo,
                    selectedVideoIDs: $selectedVideoIDs,
                    selectionMode: false
                )
            case .blogger(let blogger):
                VideoListView(
                    blogger: blogger,
                    focusedVideo: $selectedVideo,
                    selectedVideoIDs: $selectedVideoIDs,
                    searchText: searchText
                )
            case .root:
                SelectBloggerPrompt(
                    bloggerCount: bloggers.count,
                    onAdd: { showAddSheet = true }
                )
            }
        }
    }

    // MARK: - 批量操作

    private func selectAllVideos() {
        guard let blogger = selectedBlogger else { return }
        let secUid = blogger.secUid
        let ids = (try? modelContext.fetch(
            FetchDescriptor<Video>(
                predicate: #Predicate<Video> { video in
                    video.blogger?.secUid == secUid
                }
            )
        )) ?? []
        selectedVideoIDs = Set(ids.map(\.awemeId))
    }
}

// MARK: - 顶部通知

private struct BannerView: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        Text(message)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(DS.Palette.textPrimary)
            .padding(.horizontal, DS.Spacing.l)
            .padding(.vertical, DS.Spacing.s + 2)
            .background(.regularMaterial, in: .rect(cornerRadius: DS.Radius.m))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.m)
                    .stroke(DS.Palette.separator.opacity(0.4), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
            .onTapGesture { onDismiss() }
            .task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                onDismiss()
            }
    }
}

/// 锚定进度条 —— 刷新博主视频/元数据时显示,顶部固定
/// 风格与 BloggerAddView 内的进度 UI 一致:粉色 spinner + 文字 + 进度条
private struct RefreshProgressBar: View {
    let progress: AppState.RefreshProgress

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(spacing: DS.Spacing.s) {
                ProgressView()
                    .controlSize(.small)
                    .tint(DS.Palette.brandPink)
                Text(progress.message.isEmpty ? "正在处理…" : progress.message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.Palette.brandPink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
            }
            // 只有有确定进度时才显示进度条 —— 否则只显示上方 spinner + 文字
            // (避免 macOS 不定 ProgressView 的"来回滑动永不停"视觉)
            if let fraction = progress.fraction, fraction > 0 {
                ProgressView(value: min(fraction, 1.0), total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(DS.Palette.brandPink)
            }
        }
        .padding(.horizontal, DS.Spacing.l)
        .padding(.vertical, DS.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.bgWindow)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DS.Palette.separator.opacity(0.4))
                .frame(height: 0.5)
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Blogger.self, Video.self, Transcript.self], inMemory: true)
        .environment(AppState())
}
