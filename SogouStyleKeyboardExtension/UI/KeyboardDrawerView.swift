import UIKit

/// Hamster-style minimal 2x4 integrated function drawer:
/// 方案切换 | 配色切换 | 字体大小 | 剪贴板(20条)
/// 手写板   | 键盘叠写 | 常用语   | 模糊音
public final class KeyboardDrawerView: UIView {

    public enum DrawerAction: Int, CaseIterable {
        case cycleScheme = 0
        case cycleColorTheme
        case cycleCandidateFontSize
        case clipboardHistory
        case handwritingPanel
        case overlayHandwriting
        case presetPhrases
        case fuzzyPinyin
        case toggleHaptics
        case toggleSwipeDown
        case diagnostics
    }

    public var onAction: ((DrawerAction) -> Void)?
    public var onInsertText: ((String) -> Void)?
    public var onStatusToast: ((String) -> Void)?
    public var onClose: (() -> Void)?

    private var tileButtons: [DrawerTileButton] = []
    private let hapticQuickButton = UIButton(type: .custom)
    private let swipeDownQuickButton = UIButton(type: .custom)
    private let diagQuickButton = UIButton(type: .custom)
    private let closeQuickButton = UIButton(type: .custom)

    // Sub-panel shared container for Clipboard History (max 20), Preset Phrases & Diagnostics
    private let subPanelContainer = UIView()
    private let subBackButton = UIButton(type: .custom)
    private let subTitleLabel = UILabel()
    private let subClearButton = UIButton(type: .custom)
    private let subHintLabel = UILabel()
    private let subScroll = UIScrollView()

    private enum SubPanelMode {
        case none
        case clipboard
        case phrases
        case diagnostics
    }
    private var subPanelMode: SubPanelMode = .none
    private var hasFullAccessFlag: Bool = false
    private var lastSubListWidth: CGFloat = 0
    private var lastHandwritingFlag: Bool = false
    private var lastOverlayFlag: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        backgroundColor = KeyboardTheme.panelOverlaySurface

        let gridActions: [DrawerAction] = [
            .cycleScheme, .cycleColorTheme, .cycleCandidateFontSize, .clipboardHistory,
            .handwritingPanel, .overlayHandwriting, .presetPhrases, .fuzzyPinyin
        ]
        for action in gridActions {
            let tile = DrawerTileButton()
            tile.tag = action.rawValue
            tile.addTarget(self, action: #selector(handleTileTap(_:)), for: .touchUpInside)
            addSubview(tile)
            tileButtons.append(tile)
        }

        // Compact bottom quick-switches (guaranteed to work locally even on sideloaded free Apple IDs!)
        for btn in [hapticQuickButton, swipeDownQuickButton, diagQuickButton, closeQuickButton] {
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
            btn.layer.cornerRadius = 8
            addSubview(btn)
        }
        hapticQuickButton.addTarget(self, action: #selector(handleHapticQuickTap), for: .touchUpInside)
        swipeDownQuickButton.addTarget(self, action: #selector(handleSwipeDownQuickTap), for: .touchUpInside)
        diagQuickButton.addTarget(self, action: #selector(handleDiagQuickTap), for: .touchUpInside)
        closeQuickButton.setTitle("收起", for: .normal)
        closeQuickButton.addTarget(self, action: #selector(handleCloseQuickTap), for: .touchUpInside)

        subPanelContainer.isHidden = true
        subPanelContainer.backgroundColor = backgroundColor
        addSubview(subPanelContainer)

        subBackButton.setTitle("‹ 返回", for: .normal)
        subBackButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        subBackButton.setTitleColor(KeyboardTheme.primaryText, for: .normal)
        subBackButton.contentHorizontalAlignment = .left
        subBackButton.addTarget(self, action: #selector(handleSubBack), for: .touchUpInside)
        subPanelContainer.addSubview(subBackButton)

        subTitleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        subTitleLabel.textColor = KeyboardTheme.mutedText
        subTitleLabel.textAlignment = .center
        subPanelContainer.addSubview(subTitleLabel)

        subClearButton.setTitle("清空", for: .normal)
        subClearButton.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .regular)
        subClearButton.setTitleColor(UIColor(red: 1.0, green: 0.48, blue: 0.46, alpha: 1.0), for: .normal)
        subClearButton.contentHorizontalAlignment = .right
        subClearButton.addTarget(self, action: #selector(handleSubClearClipboard), for: .touchUpInside)
        subPanelContainer.addSubview(subClearButton)

        subHintLabel.font = .systemFont(ofSize: 12)
        subHintLabel.textColor = KeyboardTheme.mutedText
        subHintLabel.textAlignment = .center
        subHintLabel.numberOfLines = 0
        subHintLabel.isHidden = true
        subPanelContainer.addSubview(subHintLabel)

        subScroll.alwaysBounceVertical = true
        subScroll.delaysContentTouches = false
        subScroll.canCancelContentTouches = true
        subPanelContainer.addSubview(subScroll)

        refreshState(isHandwritingPanel: false, isOverlayEnabled: false)
    }

    public func refreshState(isHandwritingPanel: Bool, isOverlayEnabled: Bool) {
        lastHandwritingFlag = isHandwritingPanel
        lastOverlayFlag = isOverlayEnabled
        backgroundColor = KeyboardTheme.panelOverlaySurface
        subPanelContainer.backgroundColor = KeyboardTheme.panelOverlaySurface
        subBackButton.setTitleColor(KeyboardTheme.primaryText, for: .normal)
        subTitleLabel.textColor = KeyboardTheme.mutedText
        subHintLabel.textColor = KeyboardTheme.mutedText

        let cfg = CustomConfigStore.shared.config
        let scheme = KeyboardSettings.shared.pinyinScheme
        let fuzzy = KeyboardSettings.shared.fuzzyPinyinEnabled
        let fontPt = Int(round(cfg.candidateFontSize))
        let clipCount = ClipboardHistoryStore.shared.items.count

        let specs: [(icon: String, title: String, active: Bool)] = [
            ("square.and.pencil", "方案·\(scheme.shortName)", scheme.isShuangpin),
            ("paintpalette", "配色·\(cfg.colorScheme.shortName)", false),
            ("textformat.size", "字号·\(fontPt)pt", false),
            ("doc.on.clipboard", clipCount > 0 ? "剪贴板(\(clipCount))" : "剪贴板", false),
            ("scribble.variable", isHandwritingPanel ? "返回26键" : "手写板", isHandwritingPanel),
            ("hand.draw", isOverlayEnabled ? "叠写·开" : "键盘叠写", isOverlayEnabled),
            ("text.bubble", "常用语", false),
            ("waveform", fuzzy ? "模糊音·开" : "模糊音·关", fuzzy)
        ]

        for (tile, spec) in zip(tileButtons, specs) {
            tile.configure(iconName: spec.icon, title: spec.title, isActive: spec.active)
        }

        let hapticOn = KeyboardSettings.shared.hapticFeedbackEnabled
        hapticQuickButton.setTitle(hapticOn ? "震动·开" : "震动·关", for: .normal)
        hapticQuickButton.backgroundColor = hapticOn ? KeyboardTheme.keyAccentFill : KeyboardTheme.drawerTileFill
        hapticQuickButton.setTitleColor(hapticOn ? KeyboardTheme.keyAccentTextColor : KeyboardTheme.mutedText, for: .normal)

        let swipeDownOn = cfg.enableSwipeDown
        swipeDownQuickButton.setTitle(swipeDownOn ? "下划·开" : "下划·关", for: .normal)
        swipeDownQuickButton.backgroundColor = swipeDownOn ? KeyboardTheme.keyAccentFill : KeyboardTheme.drawerTileFill
        swipeDownQuickButton.setTitleColor(swipeDownOn ? KeyboardTheme.keyAccentTextColor : KeyboardTheme.mutedText, for: .normal)

        let diag = TypingDiagnosticsStore.shared
        diagQuickButton.setTitle(diag.compactBadgeTitle, for: .normal)
        let diagActive = diag.isAutoUploadEnabled && diag.hasBoundToken
        diagQuickButton.backgroundColor = diagActive ? KeyboardTheme.keyAccentFill : KeyboardTheme.drawerTileFill
        diagQuickButton.setTitleColor(diagActive ? KeyboardTheme.keyAccentTextColor : KeyboardTheme.mutedText, for: .normal)

        closeQuickButton.backgroundColor = KeyboardTheme.drawerTileFill
        closeQuickButton.setTitleColor(KeyboardTheme.primaryText, for: .normal)
    }

    public func showDiagnosticsPanel(hasFullAccess: Bool) {
        hasFullAccessFlag = hasFullAccess
        subPanelMode = .diagnostics
        subPanelContainer.isHidden = false
        subClearButton.isHidden = true
        subTitleLabel.text = "纠错日志 · 私有上报"
        rebuildSubList()
    }

    public func showClipboardPanel(hasFullAccess: Bool) {
        hasFullAccessFlag = hasFullAccess
        ClipboardHistoryStore.shared.captureSystemPasteboardIfNeeded(hasFullAccess: hasFullAccess)
        subPanelMode = .clipboard
        subPanelContainer.isHidden = false
        subClearButton.isHidden = false
        let count = ClipboardHistoryStore.shared.items.count
        subTitleLabel.text = "剪贴板（\(count)/\(ClipboardHistoryStore.maxItems)）"
        rebuildSubList()
    }

    public func showPresetPhrasesList() {
        subPanelMode = .phrases
        subPanelContainer.isHidden = false
        subClearButton.isHidden = true
        subTitleLabel.text = "常用语"
        rebuildSubList()
    }

    public func resetToGrid() {
        subPanelMode = .none
        subPanelContainer.isHidden = true
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        let padX: CGFloat = 16
        let padY: CGFloat = 10
        let bottomStripH: CGFloat = 30
        let hGap: CGFloat = 12
        let vGap: CGFloat = 10
        let cols = 4
        let rows = 2

        let gridAvailH = max(120, h - bottomStripH - padY * 2 - 8)
        let tileW = (w - padX * 2 - hGap * CGFloat(cols - 1)) / CGFloat(cols)
        let tileH = min((gridAvailH - vGap * CGFloat(rows - 1)) / CGFloat(rows), 78)
        let totalGridH = tileH * CGFloat(rows) + vGap * CGFloat(rows - 1)
        let startY = padY + max(0, floor((gridAvailH - totalGridH) * 0.5))

        for (idx, tile) in tileButtons.enumerated() {
            let r = idx / cols
            let c = idx % cols
            tile.frame = CGRect(
                x: padX + CGFloat(c) * (tileW + hGap),
                y: startY + CGFloat(r) * (tileH + vGap),
                width: tileW,
                height: tileH
            )
        }

        let quickY = h - bottomStripH - 8
        let quickGap: CGFloat = 8
        let quickW = (w - padX * 2 - quickGap * 3) / 4.0
        hapticQuickButton.frame = CGRect(x: padX, y: quickY, width: quickW, height: bottomStripH)
        swipeDownQuickButton.frame = CGRect(x: padX + (quickW + quickGap), y: quickY, width: quickW, height: bottomStripH)
        diagQuickButton.frame = CGRect(x: padX + (quickW + quickGap) * 2, y: quickY, width: quickW, height: bottomStripH)
        closeQuickButton.frame = CGRect(x: padX + (quickW + quickGap) * 3, y: quickY, width: quickW, height: bottomStripH)

        subPanelContainer.frame = bounds
        subBackButton.frame = CGRect(x: 14, y: 6, width: 70, height: 30)
        subClearButton.frame = CGRect(x: w - 68, y: 6, width: 54, height: 30)
        subTitleLabel.frame = CGRect(x: 84, y: 6, width: w - 168, height: 30)
        subHintLabel.frame = CGRect(x: 16, y: 46, width: w - 32, height: max(40, h - 60))
        subScroll.frame = CGRect(x: 0, y: 38, width: w, height: max(0, h - 42))
        if subPanelMode != .none && abs(w - lastSubListWidth) > 0.5 {
            rebuildSubList()
        }
    }

    private func rebuildSubList() {
        subScroll.subviews.forEach { $0.removeFromSuperview() }
        let w = subScroll.bounds.width
        guard w > 0 else { return }
        lastSubListWidth = w

        let pad: CGFloat = 12
        let gap: CGFloat = 7
        let rowH: CGFloat = 40
        var y: CGFloat = 4

        switch subPanelMode {
        case .clipboard:
            let items = ClipboardHistoryStore.shared.items
            subTitleLabel.text = "剪贴板（\(items.count)/\(ClipboardHistoryStore.maxItems)）"
            if items.isEmpty {
                subHintLabel.isHidden = false
                subHintLabel.text = hasFullAccessFlag
                    ? "暂无剪贴板记录\n打开此面板时会自动读取当前剪贴板（最多 20 条，打字时不弹窗）"
                    : "剪贴板需要开启「允许完全访问」\n前往 系统设置 → 通用 → 键盘 → 搜狗风26键 开启即可自动记录最近 20 条复制"
                subScroll.contentSize = subScroll.bounds.size
                return
            }
            subHintLabel.isHidden = true
            for (idx, entry) in items.enumerated() {
                let rowView = UIView(frame: CGRect(x: pad, y: y, width: w - pad * 2, height: rowH))
                rowView.backgroundColor = KeyboardTheme.drawerTileFill
                rowView.layer.cornerRadius = 9

                let delW: CGFloat = 34
                let pasteBtn = UIButton(type: .custom)
                pasteBtn.tag = idx
                pasteBtn.frame = CGRect(x: 10, y: 0, width: rowView.bounds.width - delW - 12, height: rowH)
                pasteBtn.contentHorizontalAlignment = .left
                let oneLine = entry.text.replacingOccurrences(of: "\n", with: " ↵ ")
                pasteBtn.setTitle(oneLine, for: .normal)
                pasteBtn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
                pasteBtn.titleLabel?.font = .systemFont(ofSize: 14)
                pasteBtn.titleLabel?.lineBreakMode = .byTruncatingTail
                pasteBtn.addTarget(self, action: #selector(handleClipboardItemTap(_:)), for: .touchUpInside)
                rowView.addSubview(pasteBtn)

                let delBtn = UIButton(type: .custom)
                delBtn.tag = idx
                delBtn.frame = CGRect(x: rowView.bounds.width - delW, y: 0, width: delW, height: rowH)
                delBtn.setTitle("×", for: .normal)
                delBtn.setTitleColor(KeyboardTheme.mutedText, for: .normal)
                delBtn.titleLabel?.font = .systemFont(ofSize: 18, weight: .regular)
                delBtn.addTarget(self, action: #selector(handleClipboardDeleteTap(_:)), for: .touchUpInside)
                rowView.addSubview(delBtn)

                subScroll.addSubview(rowView)
                y += rowH + gap
            }

        case .phrases:
            let phrases = CustomConfigStore.shared.config.customPhrases
            if phrases.isEmpty {
                subHintLabel.isHidden = false
                subHintLabel.text = "暂无常用语\n前往宿主 App「预设与联想词」添加自定义快捷短语即可在此一键输入"
                subScroll.contentSize = subScroll.bounds.size
                return
            }
            subHintLabel.isHidden = true
            for (idx, entry) in phrases.enumerated() {
                let btn = UIButton(type: .custom)
                btn.tag = idx
                btn.frame = CGRect(x: pad, y: y, width: w - pad * 2, height: rowH)
                btn.backgroundColor = KeyboardTheme.drawerTileFill
                btn.layer.cornerRadius = 9
                btn.contentHorizontalAlignment = .left
                btn.setTitle("   [\(entry.code)]  \(entry.text)", for: .normal)
                btn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 14.5)
                btn.titleLabel?.lineBreakMode = .byTruncatingTail
                btn.addTarget(self, action: #selector(handlePhraseTap(_:)), for: .touchUpInside)
                subScroll.addSubview(btn)
                y += rowH + gap
            }

        case .diagnostics:
            subHintLabel.isHidden = true
            let diag = TypingDiagnosticsStore.shared
            let infoCard = UILabel()
            infoCard.numberOfLines = 0
            infoCard.font = .systemFont(ofSize: 12)
            infoCard.textColor = KeyboardTheme.mutedText
            infoCard.backgroundColor = KeyboardTheme.drawerTileFill
            infoCard.layer.cornerRadius = 9
            infoCard.layer.masksToBounds = true
            let tokenLine = diag.hasBoundToken ? "已绑定（\(diag.maskedToken)）" : "未绑定（复制 Fine-grained Token 后点下方绑定）"
            let accessLine = hasFullAccessFlag ? "已开" : "未开（需开启完全访问）"
            infoCard.text = "  仓库：\(diag.targetRepo)（私有）\n  Token：\(tokenLine)\n  待传：\(diag.pendingEventCount) 条 · 状态：\(diag.lastUploadStatus) · 完全访问：\(accessLine)"
            infoCard.frame = CGRect(x: pad, y: y, width: w - pad * 2, height: 58)
            subScroll.addSubview(infoCard)
            y += 58 + gap

            func addDiagButton(_ title: String, accent: Bool = false, destructive: Bool = false, action: Selector) {
                let btn = UIButton(type: .custom)
                btn.frame = CGRect(x: pad, y: y, width: w - pad * 2, height: 36)
                btn.layer.cornerRadius = 9
                btn.titleLabel?.font = .systemFont(ofSize: 13.5, weight: accent ? .semibold : .medium)
                if accent {
                    btn.backgroundColor = KeyboardTheme.keyAccentFill
                    btn.setTitleColor(KeyboardTheme.keyAccentTextColor, for: .normal)
                } else {
                    btn.backgroundColor = KeyboardTheme.drawerTileFill
                    btn.setTitleColor(
                        destructive ? UIColor(red: 1.0, green: 0.48, blue: 0.46, alpha: 1.0) : KeyboardTheme.primaryText,
                        for: .normal
                    )
                }
                btn.setTitle(title, for: .normal)
                btn.addTarget(self, action: action, for: .touchUpInside)
                subScroll.addSubview(btn)
                y += 36 + gap
            }

            addDiagButton(diag.hasBoundToken ? "重新绑定剪贴板 Token" : "绑定剪贴板 Token（自动验证上传）", accent: !diag.hasBoundToken, action: #selector(handleDiagBindToken))
            addDiagButton("立即上传到私有仓库（待传 \(diag.pendingEventCount) 条）", accent: diag.hasBoundToken, action: #selector(handleDiagUploadNow))
            addDiagButton("自动采样与上报：\(diag.isAutoUploadEnabled ? "已开启" : "已关闭")", action: #selector(handleDiagToggleAuto))
            addDiagButton("脱敏档位：\(diag.privacyMode.displayName)（点击切换）", action: #selector(handleDiagTogglePrivacy))
            addDiagButton("复制脱敏 JSON 到剪贴板（手动备份）", action: #selector(handleDiagCopyJSON))
            addDiagButton("清空本地待传日志", destructive: true, action: #selector(handleDiagClearLogs))
            if diag.hasBoundToken {
                addDiagButton("解除 Token 绑定", destructive: true, action: #selector(handleDiagUnbindToken))
            }

        case .none:
            break
        }

        subScroll.contentSize = CGSize(width: w, height: max(y + 8, subScroll.bounds.height))
    }

    @objc private func handleTileTap(_ sender: DrawerTileButton) {
        guard let action = DrawerAction(rawValue: sender.tag) else { return }
        if action == .presetPhrases {
            showPresetPhrasesList()
        } else {
            onAction?(action)
        }
    }

    @objc private func handleSubBack() {
        resetToGrid()
    }

    @objc private func handleSubClearClipboard() {
        ClipboardHistoryStore.shared.clearAll()
        rebuildSubList()
    }

    @objc private func handleClipboardItemTap(_ sender: UIButton) {
        let items = ClipboardHistoryStore.shared.items
        guard sender.tag >= 0 && sender.tag < items.count else { return }
        onInsertText?(items[sender.tag].text)
        resetToGrid()
        onClose?()
    }

    @objc private func handleClipboardDeleteTap(_ sender: UIButton) {
        ClipboardHistoryStore.shared.deleteItem(at: sender.tag)
        rebuildSubList()
    }

    @objc private func handlePhraseTap(_ sender: UIButton) {
        let phrases = CustomConfigStore.shared.config.customPhrases
        guard sender.tag >= 0 && sender.tag < phrases.count else { return }
        onInsertText?(phrases[sender.tag].text)
        resetToGrid()
        onClose?()
    }

    @objc private func handleHapticQuickTap() {
        onAction?(.toggleHaptics)
    }

    @objc private func handleSwipeDownQuickTap() {
        onAction?(.toggleSwipeDown)
    }

    @objc private func handleDiagQuickTap() {
        onAction?(.diagnostics)
    }

    @objc private func handleDiagBindToken() {
        let res = TypingDiagnosticsStore.shared.bindTokenFromPasteboard(hasFullAccess: hasFullAccessFlag)
        onStatusToast?(res.message)
        refreshState(isHandwritingPanel: lastHandwritingFlag, isOverlayEnabled: lastOverlayFlag)
        rebuildSubList()
        if res.ok {
            TypingDiagnosticsStore.shared.uploadNow(hasFullAccess: hasFullAccessFlag, allowEmptyPing: true) { [weak self] _, msg in
                self?.onStatusToast?(msg)
                self?.rebuildSubList()
            }
        }
    }

    @objc private func handleDiagUploadNow() {
        onStatusToast?("正在上传到私有仓库…")
        TypingDiagnosticsStore.shared.uploadNow(hasFullAccess: hasFullAccessFlag, allowEmptyPing: true) { [weak self] _, msg in
            self?.onStatusToast?(msg)
            self?.rebuildSubList()
        }
    }

    @objc private func handleDiagToggleAuto() {
        let diag = TypingDiagnosticsStore.shared
        diag.isAutoUploadEnabled = !diag.isAutoUploadEnabled
        onStatusToast?(diag.isAutoUploadEnabled ? "已开启自动采样与上报" : "已关闭自动采样与上报")
        refreshState(isHandwritingPanel: lastHandwritingFlag, isOverlayEnabled: lastOverlayFlag)
        rebuildSubList()
    }

    @objc private func handleDiagTogglePrivacy() {
        let diag = TypingDiagnosticsStore.shared
        diag.privacyMode = (diag.privacyMode == .corrections) ? .pureCoords : .corrections
        onStatusToast?("脱敏档位：\(diag.privacyMode.displayName)")
        rebuildSubList()
    }

    @objc private func handleDiagCopyJSON() {
        guard hasFullAccessFlag else {
            onStatusToast?("需开启「允许完全访问」才能写入剪贴板")
            return
        }
        if let json = TypingDiagnosticsStore.shared.buildJSONString() {
            UIPasteboard.general.string = json
            onStatusToast?("已复制脱敏诊断 JSON 到剪贴板")
        } else {
            onStatusToast?("生成诊断 JSON 失败")
        }
    }

    @objc private func handleDiagClearLogs() {
        TypingDiagnosticsStore.shared.clearLocalLogs()
        onStatusToast?("已清空本地待传日志")
        rebuildSubList()
    }

    @objc private func handleDiagUnbindToken() {
        TypingDiagnosticsStore.shared.unbindToken()
        onStatusToast?("已解除本地 Token 绑定")
        refreshState(isHandwritingPanel: lastHandwritingFlag, isOverlayEnabled: lastOverlayFlag)
        rebuildSubList()
    }

    @objc private func handleCloseQuickTap() {
        onClose?()
    }
}

private final class DrawerTileButton: UIControl {
    private let cardView = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    override var isHighlighted: Bool {
        didSet { cardView.alpha = isHighlighted ? 0.65 : 1.0 }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        cardView.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
        cardView.layer.cornerRadius = 13
        cardView.isUserInteractionEnabled = false
        addSubview(cardView)

        iconView.contentMode = .center
        iconView.tintColor = UIColor(white: 0.92, alpha: 1.0)
        iconView.isUserInteractionEnabled = false
        cardView.addSubview(iconView)

        titleLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        titleLabel.textColor = UIColor(white: 0.72, alpha: 1.0)
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.75
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(iconName: String, title: String, isActive: Bool) {
        let cfg = UIImage.SymbolConfiguration(pointSize: 21, weight: .light)
        iconView.image = UIImage(systemName: iconName, withConfiguration: cfg)
        titleLabel.text = title
        if isActive {
            cardView.backgroundColor = KeyboardTheme.keyAccentFill
            iconView.tintColor = KeyboardTheme.keyAccentTextColor
            titleLabel.textColor = KeyboardTheme.primaryText
        } else {
            cardView.backgroundColor = KeyboardTheme.drawerTileFill
            iconView.tintColor = KeyboardTheme.primaryText
            titleLabel.textColor = KeyboardTheme.mutedText
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        let labelH: CGFloat = 18
        let cardSide = min(w - 8, h - labelH - 4)
        cardView.frame = CGRect(x: (w - cardSide) * 0.5, y: 0, width: cardSide, height: cardSide)
        iconView.frame = cardView.bounds
        titleLabel.frame = CGRect(x: 0, y: cardSide + 4, width: w, height: labelH)
    }
}
