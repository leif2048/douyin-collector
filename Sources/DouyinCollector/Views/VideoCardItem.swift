import AppKit

/// 单个视频卡片(AppKit 原生,NSCollectionViewItem 子类)
/// ─────────────────────────────────────────────────
/// 这是真正"自绘"的实现 —— 完全脱离 SwiftUI view tree。
///
/// 优势:
/// - 零 SwiftUI diff 开销
/// - NSCollectionView 自动 cell 复用(virtualization)
/// - NSImageView 直接显示(配合 ImageCache = 0 网络 IO)
/// - 选中态用 CALayer 绘制(60fps)
///
/// 视觉与 SwiftUI 视频卡片保持一致:
/// - 3:4 封面 + 黑色 letterbox
/// - 标题(2 行截断)
/// - meta(状态 + 点赞 + 时间)
/// - 选中态:粉色边框 + 浅粉底
final class VideoCardItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("VideoCardItem")

    // MARK: - 子视图

    private var containerLayer: CALayer!  // 圆角 + 边框 + 选中态背景
    private var coverContainer: NSView!   // 封面容器(letterbox 背景)
    private var coverImageView: NSImageView!
    private var durationChip: NSTextField!
    private var titleLabel: NSTextField!
    private var metaLabel: NSTextField!
    private var dateLabel: NSTextField!   // 发布日期,单独一行(meta 下方)
    private var checkmarkView: NSImageView!  // 右上角勾选框(仅勾选模式可见)
    private var checkmarkBackground: NSView! // 勾选框的圆形底(暗色 / 粉色)
    private var mdBadgeButton: NSButton!     // 左下角 MD 入口(已生成时显示,点击调起 VSCode)
    private var newBadgeLabel: NSTextField! // 左上角 NEW 角标(未下载时显示)
    // 通用进度遮罩:转写 / MD 任意一项在跑都复用同一组视图(转写优先,MD 后到不抢占)
    private var runningOverlay: NSView!
    private var runningLabel: NSTextField!
    private var runningBar: NSView!
    /// 当前遮罩展示的是哪个任务;nil = 隐藏。优先级:MD > transcript
    private var runningKind: String?

    // 状态色
    private static let statusGreen = NSColor(red: 0.15, green: 0.78, blue: 0.42, alpha: 1)

    // MARK: - 状态

    private var currentVideo: Video?
    private var imageLoadTask: Task<Void, Never>?

    // 调色板(同步 SwiftUI 的 DS.Palette.brandPink) —— 反应式,跟随 ThemeRuntime
    // 注意:计算属性意味着每次访问都查 ThemeRuntime.shared.current;
    // 在 cell 重新 configure 时(主题切换后由 VideoGridView reloadData 触发)即时拿到新色。
    private static var brandPink: NSColor { ThemeRuntime.shared.current.nsBrand }
    private static var brandPinkTint: NSColor { brandPink.withAlphaComponent(0.08) }
    private static let textPrimary = NSColor.labelColor
    private static let textSecondary = NSColor.secondaryLabelColor
    private static let textTertiary = NSColor.tertiaryLabelColor
    private static let separator = NSColor.separatorColor
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
    /// 绝对日期格式化器 —— 用于卡片第二行(单独显示发布日期)
    private static let absoluteDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    override func loadView() {
        let container = NSView()
        container.frame = NSRect(x: 0, y: 0, width: 220, height: 384)
        container.wantsLayer = true

        // 圆角容器(用于选中态的边框 + 背景)
        containerLayer = CALayer()
        containerLayer.cornerRadius = 10
        containerLayer.cornerCurve = .continuous
        containerLayer.borderWidth = 0
        containerLayer.borderColor = NSColor.clear.cgColor
        containerLayer.backgroundColor = NSColor.clear.cgColor
        container.layer = containerLayer

        // 封面区(3:4)
        coverContainer = NSView()
        coverContainer.wantsLayer = true
        coverContainer.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.06).cgColor
        coverContainer.layer?.cornerRadius = 8
        coverContainer.layer?.cornerCurve = .continuous
        coverContainer.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(coverContainer)

        coverImageView = NSImageView()
        coverImageView.imageScaling = .scaleProportionallyUpOrDown
        coverImageView.imageAlignment = .alignCenter
        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverContainer.addSubview(coverImageView)

        // 时长徽标(右下)
        durationChip = makeDurationChip(font: .monospacedSystemFont(ofSize: 9, weight: .semibold))
        durationChip.translatesAutoresizingMaskIntoConstraints = false
        coverContainer.addSubview(durationChip)

        // MD 入口按钮(左下角)—— 已生成 MD 时显示,点击调起 VSCode
        mdBadgeButton = NSButton(title: "", target: self, action: #selector(openMarkdownInVSCode))
        mdBadgeButton.bezelStyle = .inline
        mdBadgeButton.isBordered = false
        mdBadgeButton.imageScaling = .scaleProportionallyDown
        mdBadgeButton.wantsLayer = true
        mdBadgeButton.layer?.cornerRadius = 4
        mdBadgeButton.layer?.masksToBounds = true
        mdBadgeButton.translatesAutoresizingMaskIntoConstraints = false
        mdBadgeButton.toolTip = "在 VSCode 中打开 Markdown"
        mdBadgeButton.isHidden = true
        coverContainer.addSubview(mdBadgeButton)

        // NEW 角标(左上角,未下载时显示)
        newBadgeLabel = makeNewBadge()
        newBadgeLabel.translatesAutoresizingMaskIntoConstraints = false
        newBadgeLabel.isHidden = true
        coverContainer.addSubview(newBadgeLabel)

        // 进度遮罩(转写 / MD 共用) + 文字 + 进度条
        runningOverlay = NSView()
        runningOverlay.wantsLayer = true
        runningOverlay.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        runningOverlay.layer?.cornerRadius = 8
        runningOverlay.layer?.cornerCurve = .continuous
        runningOverlay.translatesAutoresizingMaskIntoConstraints = false
        runningOverlay.isHidden = true
        coverContainer.addSubview(runningOverlay)

        runningLabel = NSTextField(labelWithString: "")
        runningLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        runningLabel.textColor = .white
        runningLabel.alignment = .center
        runningLabel.translatesAutoresizingMaskIntoConstraints = false
        runningOverlay.addSubview(runningLabel)

        runningBar = NSView()
        runningBar.wantsLayer = true
        runningBar.layer?.backgroundColor = Self.brandPink.cgColor
        runningBar.layer?.cornerRadius = 1.5
        runningBar.translatesAutoresizingMaskIntoConstraints = false
        runningOverlay.addSubview(runningBar)

        // 勾选框(右上角)—— 圆形底 + 居中符号
        checkmarkBackground = NSView()
        checkmarkBackground.wantsLayer = true
        checkmarkBackground.layer?.cornerRadius = 12
        checkmarkBackground.layer?.borderWidth = 1.5
        checkmarkBackground.translatesAutoresizingMaskIntoConstraints = false
        checkmarkBackground.isHidden = true
        coverContainer.addSubview(checkmarkBackground)

        checkmarkView = NSImageView()
        checkmarkView.imageScaling = .scaleProportionallyDown
        checkmarkView.translatesAutoresizingMaskIntoConstraints = false
        checkmarkBackground.addSubview(checkmarkView)

        // 标题
        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = Self.textPrimary
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 2
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(titleLabel)

        // Meta
        metaLabel = NSTextField(labelWithString: "")
        metaLabel.font = .systemFont(ofSize: 11, weight: .regular)
        metaLabel.textColor = Self.textSecondary
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(metaLabel)

        // 日期:单独一行,在 meta 下方
        dateLabel = NSTextField(labelWithString: "")
        dateLabel.font = .systemFont(ofSize: 11, weight: .regular)
        dateLabel.textColor = Self.textTertiary
        dateLabel.lineBreakMode = .byTruncatingTail
        dateLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(dateLabel)

        // Auto Layout
        NSLayoutConstraint.activate([
            // 封面:顶部,左右对齐,3:4 比例
            coverContainer.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            coverContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            coverContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            coverContainer.heightAnchor.constraint(equalTo: coverContainer.widthAnchor, multiplier: 4.0/3.0),

            coverImageView.topAnchor.constraint(equalTo: coverContainer.topAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: coverContainer.leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: coverContainer.trailingAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: coverContainer.bottomAnchor),

            // 时长:封面右下角
            durationChip.bottomAnchor.constraint(equalTo: coverContainer.bottomAnchor, constant: -6),
            durationChip.trailingAnchor.constraint(equalTo: coverContainer.trailingAnchor, constant: -6),

            // MD 徽标:封面左下角(24×24)
            mdBadgeButton.bottomAnchor.constraint(equalTo: coverContainer.bottomAnchor, constant: -6),
            mdBadgeButton.leadingAnchor.constraint(equalTo: coverContainer.leadingAnchor, constant: 6),
            mdBadgeButton.widthAnchor.constraint(equalToConstant: 24),
            mdBadgeButton.heightAnchor.constraint(equalToConstant: 24),

            // NEW 角标:封面左上角
            newBadgeLabel.topAnchor.constraint(equalTo: coverContainer.topAnchor, constant: 6),
            newBadgeLabel.leadingAnchor.constraint(equalTo: coverContainer.leadingAnchor, constant: 6),

            // 进度遮罩:铺满封面
            runningOverlay.topAnchor.constraint(equalTo: coverContainer.topAnchor),
            runningOverlay.leadingAnchor.constraint(equalTo: coverContainer.leadingAnchor),
            runningOverlay.trailingAnchor.constraint(equalTo: coverContainer.trailingAnchor),
            runningOverlay.bottomAnchor.constraint(equalTo: coverContainer.bottomAnchor),

            runningLabel.centerXAnchor.constraint(equalTo: runningOverlay.centerXAnchor),
            runningLabel.centerYAnchor.constraint(equalTo: runningOverlay.centerYAnchor, constant: -6),

            // 进度条:遮罩底部,宽 = coverWidth × progress(手动 frame,跟随 progress 变化)
            runningBar.bottomAnchor.constraint(equalTo: runningOverlay.bottomAnchor),
            runningBar.leadingAnchor.constraint(equalTo: runningOverlay.leadingAnchor),
            runningBar.heightAnchor.constraint(equalToConstant: 3),

            // 勾选框:封面右上角(24×24 圆形)
            checkmarkBackground.topAnchor.constraint(equalTo: coverContainer.topAnchor, constant: 8),
            checkmarkBackground.trailingAnchor.constraint(equalTo: coverContainer.trailingAnchor, constant: -8),
            checkmarkBackground.widthAnchor.constraint(equalToConstant: 24),
            checkmarkBackground.heightAnchor.constraint(equalToConstant: 24),
            checkmarkView.centerXAnchor.constraint(equalTo: checkmarkBackground.centerXAnchor),
            checkmarkView.centerYAnchor.constraint(equalTo: checkmarkBackground.centerYAnchor),
            checkmarkView.widthAnchor.constraint(equalToConstant: 14),
            checkmarkView.heightAnchor.constraint(equalToConstant: 14),

            // 标题
            titleLabel.topAnchor.constraint(equalTo: coverContainer.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),

            // Meta
            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            metaLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            metaLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),

            // 日期:meta 下方一行
            dateLabel.topAnchor.constraint(equalTo: metaLabel.bottomAnchor, constant: 2),
            dateLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            dateLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
        ])

        view = container
    }

    override var isSelected: Bool {
        didSet { updateAppearance() }
    }

    /// 勾选模式 + 是否已勾选 —— 由 VideoGridView 的 configure 传入
    private var selectionMode: Bool = false
    private var isChecked: Bool = false

    override func prepareForReuse() {
        super.prepareForReuse()
        imageLoadTask?.cancel()
        imageLoadTask = nil
        coverImageView.image = nil
        currentVideo = nil
        titleLabel.stringValue = ""
        metaLabel.stringValue = ""
        dateLabel.stringValue = ""
        durationChip.stringValue = ""
        mdBadgeButton.isHidden = true
        newBadgeLabel.isHidden = true
        hideRunningOverlay()
        selectionMode = false
        isChecked = false
        updateCheckmark()
        updateAppearance()
    }

    // MARK: - 配置

    func configure(with video: Video, selectionMode: Bool = false, isChecked: Bool = false) {
        currentVideo = video
        self.selectionMode = selectionMode
        self.isChecked = isChecked
        titleLabel.stringValue = Self.cleanTitle(video.title)
        metaLabel.attributedStringValue = Self.metaLine(for: video)
        dateLabel.attributedStringValue = Self.dateLine(for: video)
        configureDurationChip(for: video)
        configureNewBadge(for: video)
        configureMarkdownUI(for: video)
        configureTranscriptOverlay(for: video)
        loadCover(urlString: video.coverURL)
        updateCheckmark()
        updateAppearance()
    }

    /// 轻量更新:只刷新勾选状态(右上角 + 卡片边框),不重算 metaLine、不重新 loadCover
    /// 用于详情面板出/入场时,SwiftUI 频繁触发 updateNSView 的场景,避免可见 cell 抖动
    func updateSelectionState(selectionMode: Bool, isChecked: Bool) {
        guard self.selectionMode != selectionMode || self.isChecked != isChecked else { return }
        self.selectionMode = selectionMode
        self.isChecked = isChecked
        updateCheckmark()
        updateAppearance()
    }

    /// 轻量更新:转写状态变化(从 .transcriptStateChanged 通知回调)
    /// 不重算整张 metaLine,只刷进度遮罩,避免 SwiftUI 频繁触发 updateNSView 时整张卡闪烁
    /// 优先级:MD 已经在跑时,转写 overlay 不抢占(后到的让位先到的)
    func updateTranscriptState(status: String, progress: Double, stage: String) {
        if status == TranscriptStatus.running.rawValue {
            // MD 已经占了遮罩 → 让位
            if runningKind == "markdown" { return }
            showRunningOverlay(kind: "transcribe", progress: progress, stage: stage)
        } else {
            // 完成 / 失败 → 如果是当前正在显示的转写 overlay,隐藏
            if runningKind == "transcribe" {
                hideRunningOverlay()
            }
        }
    }

    /// 轻量更新:下载状态变化(从 .downloadStateChanged 通知回调)
    /// 下载进度的视觉反馈在 metaLine 文字(↓ 下载 NN%),所以只重算 metaLabel
    func updateDownloadState(status: String, progress: Double) {
        guard let video = currentVideo else { return }
        // 镜像通知里的最新 status / progress 到本地(避免 SwiftData 还没刷)
        video.downloadStatus = DownloadStatus(rawValue: status) ?? .idle
        video.downloadProgress = progress
        metaLabel.attributedStringValue = Self.metaLine(for: video)
        // dateLabel 不需要重算 —— 下载状态变化不影响发布日期
        configureNewBadge(for: video)
    }

    /// 轻量更新:MD 状态变化(从 .markdownStateChanged 通知回调)
    func updateMarkdownState(status: String, progress: Double) {
        mdBadgeButton.isHidden = status != MarkdownStatus.idle.rawValue
        if status == MarkdownStatus.running.rawValue {
            showRunningOverlay(kind: "markdown", progress: progress, stage: "")
        } else if status == MarkdownStatus.idle.rawValue {
            // 如果是当前在跑的 MD overlay,隐藏
            if runningKind == "markdown" {
                hideRunningOverlay()
            }
            // 配置徽标图标
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let img = NSImage(systemSymbolName: "doc.richtext.fill", accessibilityDescription: "Markdown")?
                .withSymbolConfiguration(cfg)
            img?.isTemplate = true
            mdBadgeButton.image = img
            mdBadgeButton.contentTintColor = .white
            mdBadgeButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        } else if status == MarkdownStatus.failed.rawValue {
            if runningKind == "markdown" { hideRunningOverlay() }
        }
    }

    // MARK: - 遮罩共享

    private func showRunningOverlay(kind: String, progress: Double, stage: String) {
        runningKind = kind
        runningOverlay.isHidden = false
        // 文案按 kind 区分
        switch kind {
        case "transcribe":
            let stageText: String
            switch stage {
            case "extract":    stageText = "抽音频"
            case "transcribe": stageText = "转写"
            case "save":       stageText = "保存"
            default:           stageText = "转写"
            }
            runningLabel.stringValue = "\(stageText) \(Int(progress * 100))%"
        case "markdown":
            runningLabel.stringValue = "排版中 \(Int(progress * 100))%"
        default:
            break
        }
        // 进度条宽度 = coverWidth × progress(手动 frame 跟进度)
        runningOverlay.layoutSubtreeIfNeeded()
        let coverWidth = runningOverlay.bounds.width
        runningBar.frame = NSRect(
            x: 0,
            y: 0,
            width: max(2, coverWidth * CGFloat(progress)),
            height: 3
        )
    }

    private func hideRunningOverlay() {
        runningKind = nil
        runningOverlay.isHidden = true
    }

    /// 配置 MD 相关 UI:左下徽标 + 跑进度遮罩(初次渲染时调一次)
    private func configureMarkdownUI(for video: Video) {
        switch video.markdownStatus {
        case .idle:
            mdBadgeButton.isHidden = false
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let img = NSImage(systemSymbolName: "doc.richtext.fill", accessibilityDescription: "Markdown")?
                .withSymbolConfiguration(cfg)
            img?.isTemplate = true
            mdBadgeButton.image = img
            mdBadgeButton.contentTintColor = .white
            mdBadgeButton.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        case .running:
            mdBadgeButton.isHidden = true
            showRunningOverlay(kind: "markdown", progress: video.markdownProgress, stage: "")
        default:
            mdBadgeButton.isHidden = true
        }
    }

    /// 配置转写进度遮罩(初次渲染时调一次)
    private func configureTranscriptOverlay(for video: Video) {
        // 只有在转写跑的时候才需要在这里处理 —— MD 跑的话优先显示 MD 已经在 configureMarkdownUI 里设过
        if video.transcriptStatus == .running {
            showRunningOverlay(
                kind: "transcribe",
                progress: video.transcriptProgress,
                stage: video.transcriptStage.rawValue
            )
        } else if runningKind == "transcribe" {
            // 状态已不再是 running,清除(避免上次复用)
            hideRunningOverlay()
        }
    }

    /// 用户点了 MD 徽标 → 调起 VSCode 打开 .md
    @objc private func openMarkdownInVSCode() {
        guard let video = currentVideo,
              let blogger = video.blogger else { return }
        let dir = FileStorage.transcriptDirectory(blogger.nickname)
        let baseName = FileStorage.videoBaseName(publishDate: video.publishDate, title: video.title)
        let mdURL = dir.appendingPathComponent("\(baseName).md")

        guard FileManager.default.fileExists(atPath: mdURL.path) else {
            AppLog.whisper.error("MD 文件不存在:\(mdURL.path)")
            return
        }

        // 优先用 VSCode URL scheme(已注册的话直接调起)
        let encoded = mdURL.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? mdURL.path
        if let vscodeURL = URL(string: "vscode://file\(encoded)"),
           NSWorkspace.shared.open(vscodeURL) {
            return
        }
        // 回退:用 open -a 显式指定 VSCode
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Visual Studio Code", mdURL.path]
        do {
            try process.run()
        } catch {
            // 最后兜底:用系统默认 app 打开
            NSWorkspace.shared.open(mdURL)
        }
    }

    /// 刷新右上角勾选标记
    /// - 非勾选模式:隐藏
    /// - 勾选模式 + 未勾选:空圆框(半透明黑底 + 白色描边)
    /// - 勾选模式 + 已勾选:粉色实心圆 + 白色对勾
    private func updateCheckmark() {
        guard let bgLayer = checkmarkBackground.layer else { return }
        checkmarkBackground.isHidden = !selectionMode
        guard selectionMode else {
            checkmarkView.image = nil
            return
        }

        if isChecked {
            bgLayer.backgroundColor = Self.brandPink.cgColor
            bgLayer.borderColor = NSColor.white.cgColor
            bgLayer.borderWidth = 1.5
            let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
            let img = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "已勾选")?
                .withSymbolConfiguration(cfg)
            img?.isTemplate = true
            checkmarkView.image = img
            checkmarkView.contentTintColor = .white
        } else {
            bgLayer.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
            bgLayer.borderColor = NSColor.white.withAlphaComponent(0.85).cgColor
            bgLayer.borderWidth = 1.5
            checkmarkView.image = nil
        }
    }

    private func configureNewBadge(for video: Video) {
        // NEW 角标: 未下载 + 非下载中 → 显示; 其余隐藏
        newBadgeLabel.isHidden = video.isDownloaded || video.downloadStatus == .downloading
    }

    private func configureDurationChip(for video: Video) {
        if video.duration > 0 {
            durationChip.stringValue = " \(video.formattedDuration) "
            durationChip.textColor = .white
            durationChip.backgroundColor = NSColor.black.withAlphaComponent(0.70)
            durationChip.drawsBackground = true
            durationChip.isBordered = false
            durationChip.isHidden = false
        } else {
            durationChip.isHidden = true
        }
    }

    private func loadCover(urlString: String?) {
        imageLoadTask?.cancel()
        coverImageView.image = nil

        guard let urlString, let url = URL(string: urlString) else { return }

        // 同步查缓存
        if let cached = ImageCache.shared.cached(url) {
            coverImageView.image = cached
            return
        }
        // 异步下载 + 缓存
        imageLoadTask = Task { [weak self] in
            let image = await ImageCache.shared.load(url)
            await MainActor.run {
                guard let self else { return }
                guard self.currentVideo?.coverURL == urlString else { return }
                self.coverImageView.image = image
            }
        }
    }

    // MARK: - 选中态(60fps CALayer)

    private func updateAppearance() {
        guard let layer = containerLayer else { return }
        // 高亮条件:NSCV 内部选中(普通模式键盘焦点) 或 勾选模式下已勾选
        let highlighted = isSelected || (selectionMode && isChecked)
        if highlighted {
            layer.borderColor = Self.brandPink.cgColor
            layer.borderWidth = 2
            layer.backgroundColor = Self.brandPinkTint.cgColor
        } else {
            layer.borderColor = NSColor.clear.cgColor
            layer.borderWidth = 0
            layer.backgroundColor = NSColor.clear.cgColor
        }
    }

    // MARK: - 格式化

    private static func cleanTitle(_ raw: String) -> String {
        if let r = raw.range(of: " #") { return String(raw[..<r.lowerBound]) }
        if raw.hasSuffix("#") { return String(raw.dropLast()) }
        return raw
    }

    private static func metaLine(for video: Video) -> NSAttributedString {
        // 第一行:状态(可多个)· ♥ 点赞
        // 状态用对应语义色,其它用 secondaryLabel
        // 注意:日期已拆到第二行 (dateLine)
        let result = NSMutableAttributedString()
        let dot = NSAttributedString(
            string: " · ",
            attributes: [
                .foregroundColor: textTertiary,
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            ]
        )

        func append(_ s: NSAttributedString) {
            if result.length > 0 { result.append(dot) }
            result.append(s)
        }

        // 1. 状态段(进行中/失败 优先于稳态;稳态可同时显示"已下载""已转写""已生成 MD")
        switch video.downloadStatus {
        case .downloading:
            append(coloredSegment("↓ 下载 \(Int(video.downloadProgress * 100))%", color: brandPink))
        case .failed:
            append(coloredSegment("下载失败", color: brandPink))
        default:
            if video.transcriptStatus == .running {
                append(coloredSegment("✎ 转写 \(Int(video.transcriptProgress * 100))%", color: brandPink))
            } else if video.transcriptStatus == .failed {
                append(coloredSegment("转写失败", color: brandPink))
            } else {
                if video.isDownloaded {
                    append(coloredSegment("✓ 已下载", color: statusGreen))
                }
                if video.isTranscribed {
                    append(coloredSegment("✎ 已转写", color: statusGreen))
                }
                // AI 排版(MD)状态 —— 只在已转写且非 none 时追加
                switch video.markdownStatus {
                case .running:
                    append(coloredSegment("✦ 排版中 \(Int(video.markdownProgress * 100))%", color: brandPink))
                case .failed:
                    append(coloredSegment("排版失败", color: brandPink))
                case .idle:
                    append(coloredSegment("✦ 已生成 MD", color: statusGreen))
                default:
                    break  // none / disabled 不在卡片上显示,留给详情页
                }
            }
        }

        // 2. 点赞(品牌粉,跟 SwiftUI 版保持一致)
        if video.diggCount > 0 {
            append(coloredSegment("♥ \(formatCount(video.diggCount))", color: brandPink))
        }

        return result
    }

    /// 第二行:发布日期(绝对日期 yyyy-MM-dd)
    private static func dateLine(for video: Video) -> NSAttributedString {
        guard let date = video.publishDate else {
            return NSAttributedString(string: "")
        }
        return NSAttributedString(
            string: Self.absoluteDateFormatter.string(from: date),
            attributes: [
                .foregroundColor: textTertiary,
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
            ]
        )
    }

    private static func coloredSegment(_ text: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .foregroundColor: color,
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            ]
        )
    }

    private static func formatCount(_ n: Int) -> String {
        switch n {
        case 1_0000...: return String(format: "%.1f万", Double(n) / 10000)
        case 1000...:   return String(format: "%.1fk", Double(n) / 1000)
        default:        return "\(n)"
        }
    }

    private func makeNewBadge() -> NSTextField {
        let f = NSTextField(labelWithString: "NEW")
        f.font = .systemFont(ofSize: 10, weight: .bold)
        f.textColor = .white
        f.drawsBackground = true
        f.backgroundColor = Self.brandPink
        f.isBordered = false
        f.isEditable = false
        f.isSelectable = false
        f.alignment = .center
        f.wantsLayer = true
        f.layer?.cornerRadius = 3
        f.layer?.masksToBounds = true
        // 内边距通过 attributed string 实现
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        f.attributedStringValue = NSAttributedString(
            string: "NEW",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor.white,
                .paragraphStyle: para
            ]
        )
        return f
    }

    private func makeDurationChip(font: NSFont) -> NSTextField {
        let f = NSTextField(labelWithString: "")
        f.font = font
        f.textColor = .white
        f.drawsBackground = true
        f.backgroundColor = NSColor.black.withAlphaComponent(0.70)
        f.isBordered = false
        f.isEditable = false
        f.isSelectable = false
        f.alignment = .center
        f.wantsLayer = true
        f.layer?.cornerRadius = 3
        f.layer?.masksToBounds = true
        return f
    }
}
