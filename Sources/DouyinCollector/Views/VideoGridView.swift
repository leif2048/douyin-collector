import SwiftUI
import AppKit

/// 自定义 NSCollectionView —— 重写 mouseDown 处理任何点击
/// ─────────────────────────────────────────────────
/// 关键:勾选模式下**跳过 super.mouseDown**,避免 NSCollectionView 的"普通点击=单选替换"语义
/// 把上一项反选。selectionIndexPaths 全部由 updateNSView 单向同步。
final class ClickableCollectionView: NSCollectionView {
    /// 点中 item 时回调(已被选中或未选中都触发)
    var onItemClick: ((IndexPath) -> Void)?
    /// 点中空白区域时回调
    var onEmptyClick: (() -> Void)?
    /// 右击 item 时回调(弹出 context menu 用)
    var onItemRightClick: ((IndexPath, NSEvent) -> Void)?
    /// 勾选模式:为 true 时跳过 super.mouseDown 的标准选择逻辑
    var selectionMode: Bool = false

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let hitIndexPath = indexPathForItem(at: point)

        if selectionMode, hitIndexPath != nil {
            // 勾选模式 + 点中 item:完全交给我们的 toggle,不让 NSCV 走单选语义
            onItemClick?(hitIndexPath!)
            return
        }

        // 普通模式 / 点空白:走标准选择 + 回调
        super.mouseDown(with: event)
        if let indexPath = hitIndexPath {
            onItemClick?(indexPath)
        } else {
            onEmptyClick?()
        }
    }

    /// 右键点击:命中 item → 弹出 context menu;空白 → 走系统默认(取消选中)
    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let hitIndexPath = indexPathForItem(at: point)

        if let indexPath = hitIndexPath {
            onItemRightClick?(indexPath, event)
            return
        }

        super.rightMouseDown(with: event)
    }

    /// 关键:让 documentView 的 frame 始终 = layout 计算的内容尺寸,
    /// NSScrollView 才能算出正确的可滚动区域,鼠标滚轮 / 触摸板才能正常滚动。
    /// NSViewRepresentable 包裹 NSCV 的经典坑:不重写 layout() 时,frame 不会随内容更新。
    override func layout() {
        super.layout()
        guard let layout = collectionViewLayout else { return }
        let contentSize = layout.collectionViewContentSize
        if contentSize.width > 0, contentSize.height > 0,
           frame.size != contentSize {
            frame = NSRect(origin: .zero, size: contentSize)
        }
    }
}

/// 自绘视频网格 —— 用 NSCollectionView 嵌入 NSScrollView
struct VideoGridView: NSViewRepresentable {
    /// 右键菜单可选操作
    enum ContextAction {
        case refresh      // 刷新视频元数据
        case delete       // 删除记录
    }

    let videos: [Video]
    @Binding var selectedVideoIDs: Set<String>
    let selectionMode: Bool
    let onItemClick: (Video) -> Void
    let onEmptyClick: () -> Void
    /// 右键菜单触发 —— 由 VideoListView 接到后弹出 NSMenu;点中某个 action 后回调
    var onItemContextAction: ((Video, ContextAction) -> Void)? = nil

    func makeNSView(context: Context) -> NSScrollView {
        let cv = ClickableCollectionView()
        cv.dataSource = context.coordinator
        cv.delegate = context.coordinator
        cv.allowsMultipleSelection = true
        cv.backgroundColors = [.clear]
        cv.isSelectable = true
        cv.selectionMode = selectionMode

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 220, height: 384)
        layout.minimumLineSpacing = 20
        layout.minimumInteritemSpacing = 20
        layout.sectionInset = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        cv.collectionViewLayout = layout

        cv.register(VideoCardItem.self, forItemWithIdentifier: VideoCardItem.identifier)

        context.coordinator.attach(collectionView: cv)

        cv.onItemClick = { [weak coordinator = context.coordinator] indexPath in
            guard let coordinator else { return }
            let parent = coordinator.parent
            guard indexPath.item < parent.videos.count else { return }
            let video = parent.videos[indexPath.item]
            if parent.selectionMode {
                var ids = parent.selectedVideoIDs
                if ids.contains(video.awemeId) { ids.remove(video.awemeId) }
                else { ids.insert(video.awemeId) }
                parent.selectedVideoIDs = ids
            } else {
                parent.onItemClick(video)
            }
        }
        cv.onEmptyClick = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onEmptyClick()
        }
        cv.onItemRightClick = { [weak coordinator = context.coordinator] indexPath, event in
            guard let coordinator else { return }
            let parent = coordinator.parent
            guard indexPath.item < parent.videos.count else { return }
            let video = parent.videos[indexPath.item]
            // 把 event 直接传给 popUpContextMenu —— 它会用 event.locationInWindow
            // 配合 view 自动定位(等价于 SwiftUI .contextMenu 的渲染路径)
            VideoContextMenu.popUpContextMenu(
                for: video,
                with: event,
                in: cv,
                onAction: { [weak coordinator] action in
                    coordinator?.parent.onItemContextAction?(video, action)
                }
            )
        }

        // 嵌入 NSScrollView
        let scrollView = NSScrollView()
        scrollView.documentView = cv
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let cv = nsView.documentView as? ClickableCollectionView else { return }
        let coordinator = context.coordinator
        let prevSelection = coordinator.lastSelectedIDs
        let prevSelectionMode = coordinator.lastSelectionMode
        let prevFingerprint = coordinator.lastFingerprint

        coordinator.parent = self
        cv.selectionMode = selectionMode

        let fingerprint = Self.fingerprint(of: videos)
        if fingerprint != prevFingerprint {
            cv.reloadData()
            coordinator.lastFingerprint = fingerprint
            coordinator.lastSelectedIDs = selectedVideoIDs
            coordinator.lastSelectionMode = selectionMode
            let desiredSet = Set(
                videos.enumerated().compactMap { offset, video in
                    selectedVideoIDs.contains(video.awemeId)
                        ? IndexPath(item: offset, section: 0) : nil
                }
            )
            if cv.selectionIndexPaths != desiredSet {
                cv.selectionIndexPaths = desiredSet
            }
            return
        }

        let selectionChanged = prevSelection != selectedVideoIDs || prevSelectionMode != selectionMode
        if selectionChanged {
            for indexPath in cv.indexPathsForVisibleItems() {
                guard indexPath.item < videos.count,
                      let item = cv.item(at: indexPath) as? VideoCardItem else { continue }
                let video = videos[indexPath.item]
                let isChecked = selectedVideoIDs.contains(video.awemeId)
                item.updateSelectionState(selectionMode: selectionMode, isChecked: isChecked)
            }
            coordinator.lastSelectedIDs = selectedVideoIDs
            coordinator.lastSelectionMode = selectionMode
        }

        let desiredSet = Set(
            videos.enumerated().compactMap { offset, video in
                selectedVideoIDs.contains(video.awemeId)
                    ? IndexPath(item: offset, section: 0) : nil
            }
        )
        if cv.selectionIndexPaths != desiredSet {
            cv.selectionIndexPaths = desiredSet
        }
    }

    private static func fingerprint(of videos: [Video]) -> String {
        guard !videos.isEmpty else { return "empty" }
        let first = videos.first?.awemeId ?? ""
        let last = videos.last?.awemeId ?? ""
        return "\(videos.count)|\(first)|\(last)"
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate, @unchecked Sendable {
        var parent: VideoGridView
        var lastSelectedIDs: Set<String> = []
        var lastSelectionMode: Bool = false
        var lastFingerprint: String = ""

        private weak var collectionView: ClickableCollectionView?
        private var downloadObserver: NSObjectProtocol?
        private var transcriptObserver: NSObjectProtocol?
        private var markdownObserver: NSObjectProtocol?
        private var themeObserver: NSObjectProtocol?

        init(parent: VideoGridView) {
            self.parent = parent
        }

        deinit {
            if let token = downloadObserver { NotificationCenter.default.removeObserver(token) }
            if let token = transcriptObserver { NotificationCenter.default.removeObserver(token) }
            if let token = markdownObserver { NotificationCenter.default.removeObserver(token) }
            if let token = themeObserver { NotificationCenter.default.removeObserver(token) }
        }

        func attach(collectionView cv: ClickableCollectionView) {
            self.collectionView = cv
            self.downloadObserver = NotificationCenter.default.addObserver(
                forName: .downloadStateChanged, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                let awemeId = info["awemeId"] as? String ?? ""
                let status = info["status"] as? String ?? ""
                let progress = info["progress"] as? Double ?? 0
                Task { @MainActor [weak self] in
                    self?.handleStateChange(awemeId: awemeId, status: status, progress: progress, stage: "",
                        apply: { item, status, progress, _ in item.updateDownloadState(status: status, progress: progress) })
                }
            }
            self.transcriptObserver = NotificationCenter.default.addObserver(
                forName: .transcriptStateChanged, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                let awemeId = info["awemeId"] as? String ?? ""
                let status = info["status"] as? String ?? ""
                let progress = info["progress"] as? Double ?? 0
                let stage = info["stage"] as? String ?? ""
                Task { @MainActor [weak self] in
                    self?.handleStateChange(awemeId: awemeId, status: status, progress: progress, stage: stage,
                        apply: { item, status, progress, stage in item.updateTranscriptState(status: status, progress: progress, stage: stage) })
                }
            }
            self.markdownObserver = NotificationCenter.default.addObserver(
                forName: .markdownStateChanged, object: nil, queue: .main
            ) { [weak self] note in
                let info = note.userInfo ?? [:]
                let awemeId = info["awemeId"] as? String ?? ""
                let status = info["status"] as? String ?? ""
                let progress = info["progress"] as? Double ?? 0
                Task { @MainActor [weak self] in
                    self?.handleStateChange(awemeId: awemeId, status: status, progress: progress, stage: "",
                        apply: { item, status, progress, _ in item.updateMarkdownState(status: status, progress: progress) })
                }
            }
            self.themeObserver = NotificationCenter.default.addObserver(
                forName: .themeDidChange, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.collectionView?.reloadData()
                }
            }
        }

        private func handleStateChange(
            awemeId: String, status: String, progress: Double, stage: String,
            apply: @escaping (VideoCardItem, String, Double, String) -> Void
        ) {
            guard let cv = collectionView else { return }
            for indexPath in cv.indexPathsForVisibleItems() {
                if let item = cv.item(at: indexPath) as? VideoCardItem,
                   item.representedObject is Video {
                    let video = parent.videos[indexPath.item]
                    if video.awemeId == awemeId {
                        apply(item, status, progress, stage)
                        return
                    }
                }
            }
        }

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
            parent.videos.count
        }
        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let item = collectionView.makeItem(withIdentifier: VideoCardItem.identifier, for: indexPath)
            guard let card = item as? VideoCardItem else { return item }
            let video = parent.videos[indexPath.item]
            card.configure(with: video, selectionMode: parent.selectionMode,
                           isChecked: parent.selectedVideoIDs.contains(video.awemeId))
            return card
        }
    }
}

// MARK: - 视频右击 NSMenu

/// 视频卡片右键弹出的原生 NSMenu
/// ─────────────────────────────────────────────────
/// 为什么用 NSMenu 而不是 SwiftUI .contextMenu?
/// - VideoGridView 用 NSViewRepresentable 包裹 NSCollectionView,NSCV 不接 SwiftUI contextMenu
/// - NSMenu 是 macOS 原生体验,定位精确在鼠标点击处
/// - 视觉上与 SwiftUI .contextMenu 一致(SwiftUI contextMenu 底层也是 NSMenu)
private enum VideoContextMenu {
    /// 弹出 context menu —— 等价于 SwiftUI `.contextMenu` 的渲染路径
    /// - Parameters:
    ///   - event: 右键 NSEvent,内部自动取 locationInWindow 并定位
    ///   - view: 命中 item 的视图(collection view),用于事件归因 + 坐标转换
    static func popUpContextMenu(
        for video: Video,
        with event: NSEvent,
        in view: NSView,
        onAction: @escaping (VideoGridView.ContextAction) -> Void
    ) {
        let menu = NSMenu(title: "视频操作")

        // 刷新视频信息 —— SF Symbol 图标 + 标准 system 风格,
        // 与博主 SwiftUI .contextMenu("arrow.clockwise") 视觉一致
        let refreshItem = NSMenuItem(
            title: "刷新视频信息",
            action: #selector(MenuActionHandler.handleRefresh(_:)),
            keyEquivalent: ""
        )
        if let img = NSImage(systemSymbolName: "arrow.clockwise",
                             accessibilityDescription: "刷新") {
            img.isTemplate = true
            refreshItem.image = img
        }
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        // 删除记录 —— 与其他项样式完全一致(template 图标 + 默认黑色文字)
// SwiftUI .contextMenu Button(role: .destructive) 在 macOS 上其实也是 template tint,
// 不强行染红 —— 让系统按 accent color 统一处理
let deleteItem = NSMenuItem(
    title: "删除记录",
    action: #selector(MenuActionHandler.handleDelete(_:)),
    keyEquivalent: ""
)
if let img = NSImage(systemSymbolName: "trash",
                     accessibilityDescription: "删除") {
    img.isTemplate = true   // 关键:让 menu 用 accent color 自动 tint
    deleteItem.image = img
}
menu.addItem(deleteItem)

        // handler 持有 SwiftUI 闭包 —— 必须活着直到 popUp 返回
        // (NSMenuItem.target 是 weak,handler 局部变量保证 scope 覆盖 popUp 调用)
        let handler = MenuActionHandler(
            refresh: { onAction(.refresh) },
            delete: { onAction(.delete) }
        )
        refreshItem.target = handler
        deleteItem.target = handler

        // 关键:用 NSMenu.popUpContextMenu(_:with:for:) 而不是 menu.popUp(positioning:at:in:)
        // 这是 macOS 给 NSResponder 的标准 context menu 弹出路径,
        // 自动取 event.locationInWindow 并定位在 view 坐标系 —— 与 SwiftUI .contextMenu 渲染一致
        NSMenu.popUpContextMenu(menu, with: event, for: view)
        _ = handler  // 延长 handler 生命周期到 popUpContextMenu 返回后
    }
}

/// NSMenuItem 动作处理器 —— 用 NSObject 持有 SwiftUI 闭包
private final class MenuActionHandler: NSObject {
    let refresh: () -> Void
    let delete: () -> Void

    init(refresh: @escaping () -> Void, delete: @escaping () -> Void) {
        self.refresh = refresh
        self.delete = delete
    }

    @objc func handleRefresh(_ sender: NSMenuItem) {
        refresh()
    }

    @objc func handleDelete(_ sender: NSMenuItem) {
        delete()
    }
}
