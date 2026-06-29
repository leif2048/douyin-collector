import SwiftUI
import SwiftData

@main
struct DouyinCollectorApp: App {
    let modelContainer: ModelContainer
    @State private var appState: AppState

    init() {
        // 关闭 macOS 14+ 的 "Window Tabs" 自动启用(否则标题栏会多个 tab 切换按钮)
        NSWindow.allowsAutomaticWindowTabbing = false

        // SQLite 文件落在 ~/Library/Application Support/DouyinCollector/store.sqlite
        let appSupport = try! FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let appDir = appSupport.appendingPathComponent("DouyinCollector", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        let storeURL = appDir.appendingPathComponent("store.sqlite")
        let fm = FileManager.default
        let storeExists = fm.fileExists(atPath: storeURL.path)

        let config = ModelConfiguration(url: storeURL)
        do {
            modelContainer = try ModelContainer(
                for: Blogger.self, Video.self, Transcript.self,
                configurations: config
            )
        } catch {
            if storeExists {
                AppLog.storage.warning("数据库不兼容,备份后重建: \(error)")
                Self.backupStore(storeURL: storeURL, appDir: appDir)
                for suffix in ["", "-shm", "-wal"] {
                    let url = storeURL.deletingPathExtension().appendingPathExtension("sqlite\(suffix)")
                    try? fm.removeItem(at: url)
                }
                fatalError("数据库已备份到 Backups/ 目录,请重新启动应用。")
            }
            fatalError("无法初始化 SwiftData 容器：\(error)")
        }

        // 启动时清理上次会话残留的"运行中"转写任务：
        // 协调器是单例进程级状态，进程重启后 isRunning 必然为 false，但 SwiftData 里
        // 标记为 transcriptStatus="running" 的视频不会被自动复位，会卡在中间状态。
        // 注意：这里用一个临时 AppState 实例做清理，AppState 本身已经准备好。
        let tempState = AppState()
        _ = tempState.reapStaleTranscripts(in: modelContainer)

        // 启动时一次性把历史 TXT/ 子目录下的 *.txt 移到博主根目录,与 mp4 同层
        let txtMigration = FileStorage.migrateLegacyTranscriptFolders()
        if txtMigration.moved > 0 || txtMigration.skipped > 0 {
            AppLog.storage.info("TXT 同目录迁移:已移动 \(txtMigration.moved) 个,跳过 \(txtMigration.skipped) 个")
        }

        // 启动时一次性把"{awemeId}.{mp4,txt}"老命名重命名为"YYYYMMDD-标题.{mp4,txt}"
        // 需要拉 SwiftData,所以在容器初始化之后执行
        Self.migrateVideoFilenames(in: modelContainer)

        _appState = State(initialValue: tempState)
    }

    /// 启动时:把所有 Video 的关联文件重命名为新命名(YYYYMMDD-标题)
    /// 同时更新 SwiftData 里的 localPath
    @MainActor
    private static func migrateVideoFilenames(in container: ModelContainer) {
        let context = container.mainContext
        guard let videos = try? context.fetch(FetchDescriptor<Video>()) else { return }

        let items = videos.compactMap { v -> FileStorage.VideoMigrationItem? in
            guard let blogger = v.blogger else { return nil }
            return FileStorage.VideoMigrationItem(
                awemeId: v.awemeId,
                bloggerNickname: blogger.nickname,
                newBaseName: FileStorage.videoBaseName(publishDate: v.publishDate, title: v.title)
            )
        }

        guard !items.isEmpty else { return }
        let result = FileStorage.migrateLegacyFilenames(items: items)

        // 回写 localPath
        var updatedCount = 0
        if !result.localPathUpdates.isEmpty {
            for v in videos {
                if let newPath = result.localPathUpdates[v.awemeId] {
                    v.localPath = newPath
                    updatedCount += 1
                }
            }
            try? context.save()
        }

        if result.renamed > 0 || result.skipped > 0 {
            AppLog.storage.info("文件名迁移:已重命名 \(result.renamed) 个,跳过 \(result.skipped) 个,localPath 更新 \(updatedCount) 个")
        }
    }

    /// Schema 不兼容时自动备份旧数据库到带时间戳的备份文件，然后删旧建新
    /// 备份目录：~/Library/Application Support/DouyinCollector/Backups/
    private static func backupStore(storeURL: URL, appDir: URL) {
        let fm = FileManager.default
        let backupDir = appDir.appendingPathComponent("Backups", isDirectory: true)
        try? fm.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = df.string(from: Date())

        // store.sqlite + store.sqlite-shm + store.sqlite-wal
        let suffixes = ["", "-shm", "-wal"]
        var backedUp = 0
        for suffix in suffixes {
            let src = storeURL.deletingPathExtension().appendingPathExtension("sqlite\(suffix)")
            guard fm.fileExists(atPath: src.path) else { continue }
            let dst = backupDir.appendingPathComponent("store-\(stamp).sqlite\(suffix)")
            do {
                try fm.copyItem(at: src, to: dst)
                try fm.removeItem(at: src)
                backedUp += 1
            } catch {
                AppLog.storage.error("备份/删除失败 \(src.lastPathComponent): \(error)")
            }
        }
        AppLog.storage.info("数据库迁移失败,已备份 \(backedUp) 个文件到 \(backupDir.path)")
    }

    var body: some Scene {
        WindowGroup("") {
            Group {
                if appState.showFirstRunGuide {
                    FirstRunGuideView(state: appState)
                } else {
                    ContentView()
                }
            }
            .environment(appState)
        }
        .modelContainer(modelContainer)
        .windowStyle(.titleBar)
        // 不合并 toolbar 到标题栏,避免 macOS 自动加 sidebar toggle 等系统按钮
        .commands {
            // ⌘N 添加视频(MVP:逐视频入库)
            CommandGroup(after: .newItem) {
                Button("添加视频…") {
                    NotificationCenter.default.post(name: .addVideoRequested, object: nil)
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(appState.showFirstRunGuide)
            }
            CommandGroup(replacing: .appSettings) {
                Button("偏好设置…") {
                    // 走 AppState.openSettings() 让设置页也入栈,
                    // 否则 ⌘, 开的设置页无法用 ← 返回
                    appState.openSettings()
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
            // 工具菜单
            CommandMenu("工具") {
                Button("清理卡死的转写任务") {
                    _ = appState.reapStaleTranscripts(in: modelContainer)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("刷新当前博主全部视频") {
                    NotificationCenter.default.post(name: .refreshAllRequested, object: nil)
                }
                .disabled(appState.showFirstRunGuide)
                Divider()
                Button("全选当前博主视频") {
                    NotificationCenter.default.post(name: .selectAllRequested, object: nil)
                }
                .keyboardShortcut("a", modifiers: [.command])
                .disabled(appState.showFirstRunGuide)
            }
        }
        // 注意:不再注册 `Settings { ... }` Scene。
        // ⌘, 命令走 AppState.openSettings() 推入 navStack,
        // ContentView/FirstRunGuideView 通过 showSettings(由 navStack 派生)把主区域切成 SettingsPage。
    }
}

extension Notification.Name {
    static let addVideoRequested = Notification.Name("addVideoRequested")
    static let refreshAllRequested = Notification.Name("refreshAllRequested")
    /// 切换检查器显隐(⌘I)
    static let toggleInspector = Notification.Name("toggleInspector")
    /// ⌘A 全选当前博主视频
    static let selectAllRequested = Notification.Name("selectAllRequested")
    /// 打开设置页 → 账号 tab(用于从"添加视频"对话框直达 cookie 导入)
    static let openCookieSettings = Notification.Name("openCookieSettings")
    /// 下载状态变化 —— 让 VideoGridView 实时刷新对应 cell
    /// userInfo: ["awemeId": String, "status": String, "progress": Double]
    static let downloadStateChanged = Notification.Name("downloadStateChanged")
    /// 转写状态变化 —— 让 VideoGridView 实时刷新对应 cell
    /// userInfo: ["awemeId": String, "status": String, "progress": Double, "stage": String]
    static let transcriptStateChanged = Notification.Name("transcriptStateChanged")
    /// MD 排版状态变化 —— 让 VideoGridView 实时刷新对应 cell
    /// userInfo: ["awemeId": String, "status": String, "progress": Double]
    static let markdownStateChanged = Notification.Name("markdownStateChanged")
}