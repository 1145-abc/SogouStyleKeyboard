import UIKit

/// Minimalist Sogou-style Symbol Page & "更多" Category Panel matching screenshots:
/// - Compact page: borderless floating top bar (% & 、 …… 「 」 \ ×), 1-0, ~ / : ; ( ) @ “ ”, 更多 | - _ # ? ! ， 。 | ⌫, ABC | 123 | . | ␣ | 全/半 | 回车
/// - "更多" panel: left vertical sidebar (常用 / 中文 / 英文 / 网络) + right 4-col hairline grid + bottom bar (返回 | 🔒锁定 | ⌫)
public final class SymbolKeyboardView: UIView {

    public var onInsertSymbol: ((String) -> Void)?
    public var onBackspaceTap: (() -> Void)?
    public var onBackspaceRepeat: (() -> Void)?
    public var onBackspaceSwipeStart: (() -> Void)?
    public var onBackspaceSwipeDelta: ((Int) -> Void)?
    public var onBackspaceSwipeEnd: ((Int) -> Void)?
    public var onSwitchToQwerty: (() -> Void)?
    public var onSwitchToNumpad: (() -> Void)?
    public var onSpaceTap: (() -> Void)?
    public var onReturnTap: (() -> Void)?

    private enum MoreCategory: Int, CaseIterable {
        case common = 0
        case chinese
        case english
        case math
        case internet

        var title: String {
            switch self {
            case .common: return "常用"
            case .chinese: return "中文"
            case .english: return "英文"
            case .math: return "数学"
            case .internet: return "网络"
            }
        }

        var items: [String] {
            switch self {
            case .common:
                return [
                    "$", "^", "=", "×",
                    "-", ",", "@", "!",
                    "*", "《", "》", "<",
                    "\"", "，", "。", "?",
                    "、", "：", "；", "……",
                    "“", "”", "（", "）",
                    "【", "】", "「", "」",
                    "~", "—", "·", "¥"
                ]
            case .chinese:
                return [
                    "，", "。", "、", "；",
                    "：", "？", "！", "……",
                    "——", "·", "“", "”",
                    "‘", "’", "（", "）",
                    "【", "】", "《", "》",
                    "〈", "〉", "「", "」",
                    "『", "』", "～", "￥",
                    "※", "★", "☆", "●"
                ]
            case .english:
                return [
                    ",", ".", "?", "!",
                    ":", ";", "'", "\"",
                    "(", ")", "[", "]",
                    "{", "}", "<", ">",
                    "-", "_", "+", "=",
                    "*", "/", "\\", "|",
                    "~", "`", "@", "#",
                    "$", "%", "^", "&"
                ]
            case .math:
                return [
                    "+", "-", "×", "÷",
                    "=", "≠", "≈", "≡",
                    "≤", "≥", "<", ">",
                    "±", "∓", "∞", "∝",
                    "√", "∛", "²", "³",
                    "ⁿ", "⁻¹", "½", "⅓",
                    "¼", "⅔", "¾", "‰",
                    "∑", "∏", "∫", "∬",
                    "∮", "∂", "∇", "∆",
                    "∈", "∉", "⊂", "⊃",
                    "⊆", "⊇", "∪", "∩",
                    "∅", "∀", "∃", "¬",
                    "∧", "∨", "⇒", "⇔",
                    "∴", "∵", "∠", "⊥",
                    "∥", "≅", "∼", "°",
                    "′", "″", "π", "θ",
                    "α", "β", "γ", "δ",
                    "ε", "λ", "μ", "σ",
                    "φ", "ω", "→", "↔"
                ]
            case .internet:
                return [
                    "@", "#", "www.", ".com",
                    ".cn", ".org", ".net", ".io",
                    "https://", "@qq.com", "@gmail.com", "@icloud.com",
                    "→", "←", "↑", "↓",
                    "✓", "✗", "★", "♥",
                    "^_^", "QAQ", "Orz", ">_<",
                    "TvT", "O_O", "¯\\_(ツ)_/¯", "(*^▽^*)"
                ]
            }
        }
    }

    private let topStripPairs: [(full: String, half: String)] = [
        ("%", "%"), ("&", "&"), ("、", "\\"), ("……", "..."),
        ("「", "["), ("」", "]"), ("\\", "\\"), ("×", "*")
    ]
    private let row1Digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private let row2Pairs: [(full: String, half: String)] = [
        ("~", "~"), ("/", "/"), ("：", ":"), ("；", ";"),
        ("（", "("), ("）", ")"), ("@", "@"), ("“", "\""), ("”", "\"")
    ]
    private let row3Pairs: [(full: String, half: String)] = [
        ("-", "-"), ("_", "_"), ("#", "#"), ("？", "?"),
        ("！", "!"), ("，", ","), ("。", ".")
    ]

    // Compact page views
    private let compactContainer = UIView()
    private var topStripButtons: [KeyCapButton] = []
    private var row1Buttons: [KeyCapButton] = []
    private var row2Buttons: [KeyCapButton] = []
    private var row3Buttons: [KeyCapButton] = []
    private let moreButton = KeyCapButton()
    private let backspaceButton = KeyCapButton()

    // Bottom row: ABC | 123 | . | 空格 | 全/半 | 回车
    private let abcButton = KeyCapButton()
    private let numpadButton = KeyCapButton()
    private let dotButton = KeyCapButton()
    private let spaceButton = KeyCapButton()
    private let widthModeButton = KeyCapButton()
    private let returnButton = KeyCapButton()

    // "更多" categorized panel matching Screenshot 4
    private let morePanel = UIView()
    private let moreSidebar = UIView()
    private var moreSidebarButtons: [UIButton] = []
    private let moreScrollView = UIScrollView()
    private let moreGridContainer = UIView()
    private let moreBottomBar = UIView()
    private let moreBackButton = UIButton(type: .system)
    private let moreLockButton = UIButton(type: .system)
    private let moreBackspaceButton = KeyCapButton()

    private var isFullWidth: Bool = KeyboardSettings.shared.fullWidthSymbols
    private var isShowingMorePanel: Bool = false
    private var isMorePanelLocked: Bool = true
    private var selectedCategory: MoreCategory = .common
    private var lastMoreGridWidth: CGFloat = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardTheme.touchCaptureClear
        buildCompactPage()
        buildMorePanel()
        refreshWidthModeLabels()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = KeyboardTheme.touchCaptureClear
        buildCompactPage()
        buildMorePanel()
        refreshWidthModeLabels()
    }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else {
            return nil
        }
        if isShowingMorePanel {
            return super.hitTest(point, with: event)
        }
        if let direct = super.hitTest(point, with: event), direct is KeyCapButton {
            return direct
        }
        // Snap gap touches on compact symbol page to nearest KeyCapButton
        var bestBtn: KeyCapButton?
        var bestDistSq: CGFloat = 24.0 * 24.0
        for sub in compactContainer.subviews {
            guard let btn = sub as? KeyCapButton, !btn.isHidden else { continue }
            let f = btn.frame
            let dx = max(0, max(f.minX - point.x, point.x - f.maxX))
            let dy = max(0, max(f.minY - point.y, point.y - f.maxY))
            let dSq = dx * dx + dy * dy
            if dSq < bestDistSq {
                bestDistSq = dSq
                bestBtn = btn
            }
        }
        return bestBtn ?? super.hitTest(point, with: event)
    }

    private func buildCompactPage() {
        addSubview(compactContainer)

        // Borderless floating top strip (% & 、 …… 「 」 \ ×) matching Screenshot 2
        topStripButtons = topStripPairs.enumerated().map { idx, pair in
            let btn = KeyCapButton()
            btn.keyStyle = .borderless
            btn.showsPopup = false
            btn.primaryTitle = pair.full
            btn.primaryFont = .systemFont(ofSize: 18, weight: .regular)
            btn.onTap = { [weak self] in
                guard let self = self else { return }
                let text = self.isFullWidth ? self.topStripPairs[idx].full : self.topStripPairs[idx].half
                self.onInsertSymbol?(text)
            }
            compactContainer.addSubview(btn)
            return btn
        }

        row1Buttons = row1Digits.map { digit in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = false
            btn.primaryTitle = digit
            btn.primaryFont = .systemFont(ofSize: 20.5, weight: .regular)
            btn.onTap = { [weak self] in self?.onInsertSymbol?(digit) }
            compactContainer.addSubview(btn)
            return btn
        }

        row2Buttons = row2Pairs.enumerated().map { idx, _ in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = false
            btn.primaryFont = .systemFont(ofSize: 19, weight: .regular)
            btn.onTap = { [weak self] in
                guard let self = self else { return }
                let text = self.isFullWidth ? self.row2Pairs[idx].full : self.row2Pairs[idx].half
                self.onInsertSymbol?(text)
            }
            compactContainer.addSubview(btn)
            return btn
        }

        moreButton.keyStyle = .function
        moreButton.showsPopup = false
        moreButton.primaryTitle = "更多"
        moreButton.primaryFont = .systemFont(ofSize: 14.5, weight: .regular)
        moreButton.onTap = { [weak self] in self?.setMorePanelVisible(true) }
        compactContainer.addSubview(moreButton)

        row3Buttons = row3Pairs.enumerated().map { idx, _ in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = false
            btn.primaryFont = .systemFont(ofSize: 19, weight: .regular)
            btn.onTap = { [weak self] in
                guard let self = self else { return }
                let text = self.isFullWidth ? self.row3Pairs[idx].full : self.row3Pairs[idx].half
                self.onInsertSymbol?(text)
            }
            compactContainer.addSubview(btn)
            return btn
        }

        backspaceButton.keyStyle = .function
        backspaceButton.behavior = .backspace
        backspaceButton.showsPopup = false
        backspaceButton.symbolIconPointSize = 18
        backspaceButton.symbolIconName = "delete.left"
        backspaceButton.onTap = { [weak self] in self?.onBackspaceTap?() }
        backspaceButton.onRepeatTick = { [weak self] in self?.onBackspaceRepeat?() }
        backspaceButton.onBackspaceSwipeStart = { [weak self] in self?.onBackspaceSwipeStart?() }
        backspaceButton.onBackspaceSwipeDelta = { [weak self] steps in self?.onBackspaceSwipeDelta?(steps) }
        backspaceButton.onBackspaceSwipeEnd = { [weak self] total in self?.onBackspaceSwipeEnd?(total) }
        compactContainer.addSubview(backspaceButton)

        abcButton.keyStyle = .function
        abcButton.showsPopup = false
        abcButton.primaryTitle = "ABC"
        abcButton.primaryFont = .systemFont(ofSize: 15, weight: .regular)
        abcButton.onTap = { [weak self] in self?.onSwitchToQwerty?() }
        compactContainer.addSubview(abcButton)

        numpadButton.keyStyle = .function
        numpadButton.showsPopup = false
        numpadButton.primaryTitle = "123"
        numpadButton.primaryFont = .systemFont(ofSize: 15, weight: .regular)
        numpadButton.onTap = { [weak self] in self?.onSwitchToNumpad?() }
        compactContainer.addSubview(numpadButton)

        dotButton.keyStyle = .function
        dotButton.showsPopup = false
        dotButton.primaryTitle = "."
        dotButton.primaryFont = .systemFont(ofSize: 20, weight: .regular)
        dotButton.onTap = { [weak self] in
            guard let self = self else { return }
            self.onInsertSymbol?(self.isFullWidth ? "。" : ".")
        }
        compactContainer.addSubview(dotButton)

        spaceButton.keyStyle = .regular
        spaceButton.showsPopup = false
        spaceButton.symbolIconPointSize = 16
        spaceButton.symbolIconName = "space"
        spaceButton.onTap = { [weak self] in self?.onSpaceTap?() }
        compactContainer.addSubview(spaceButton)

        widthModeButton.keyStyle = .function
        widthModeButton.showsPopup = false
        widthModeButton.primaryFont = .systemFont(ofSize: 14, weight: .regular)
        widthModeButton.onTap = { [weak self] in
            guard let self = self else { return }
            self.isFullWidth.toggle()
            KeyboardSettings.shared.fullWidthSymbols = self.isFullWidth
            self.refreshWidthModeLabels()
        }
        compactContainer.addSubview(widthModeButton)

        returnButton.keyStyle = .function
        returnButton.showsPopup = false
        returnButton.primaryTitle = "换行"
        returnButton.primaryFont = .systemFont(ofSize: 15.5, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        compactContainer.addSubview(returnButton)
    }

    private func buildMorePanel() {
        morePanel.isHidden = true
        morePanel.backgroundColor = KeyboardTheme.panelOverlaySurface
        addSubview(morePanel)

        moreSidebar.backgroundColor = KeyboardTheme.separatorColor
        morePanel.addSubview(moreSidebar)

        moreSidebarButtons = MoreCategory.allCases.map { category in
            let btn = UIButton(type: .custom)
            btn.tag = category.rawValue
            btn.setTitle(category.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 15, weight: .regular)
            btn.addTarget(self, action: #selector(handleCategoryTabTap(_:)), for: .touchUpInside)
            moreSidebar.addSubview(btn)
            return btn
        }

        moreScrollView.showsVerticalScrollIndicator = false
        moreScrollView.alwaysBounceVertical = true
        moreScrollView.delaysContentTouches = false
        moreScrollView.canCancelContentTouches = true
        morePanel.addSubview(moreScrollView)
        moreScrollView.addSubview(moreGridContainer)

        moreBottomBar.backgroundColor = KeyboardTheme.separatorColor
        morePanel.addSubview(moreBottomBar)

        moreBackButton.setTitle("返回", for: .normal)
        moreBackButton.titleLabel?.font = .systemFont(ofSize: 15.5, weight: .regular)
        moreBackButton.setTitleColor(KeyboardTheme.primaryText, for: .normal)
        moreBackButton.addTarget(self, action: #selector(handleCloseMorePanel), for: .touchUpInside)
        moreBottomBar.addSubview(moreBackButton)

        moreLockButton.tintColor = KeyboardTheme.primaryText
        moreLockButton.addTarget(self, action: #selector(handleToggleLock), for: .touchUpInside)
        moreBottomBar.addSubview(moreLockButton)
        updateLockIcon()

        moreBackspaceButton.keyStyle = .borderless
        moreBackspaceButton.behavior = .backspace
        moreBackspaceButton.showsPopup = false
        moreBackspaceButton.symbolIconPointSize = 18
        moreBackspaceButton.symbolIconName = "delete.left"
        moreBackspaceButton.onTap = { [weak self] in self?.onBackspaceTap?() }
        moreBackspaceButton.onRepeatTick = { [weak self] in self?.onBackspaceRepeat?() }
        moreBackspaceButton.onBackspaceSwipeStart = { [weak self] in self?.onBackspaceSwipeStart?() }
        moreBackspaceButton.onBackspaceSwipeDelta = { [weak self] steps in self?.onBackspaceSwipeDelta?(steps) }
        moreBackspaceButton.onBackspaceSwipeEnd = { [weak self] total in self?.onBackspaceSwipeEnd?(total) }
        moreBottomBar.addSubview(moreBackspaceButton)

        updateMoreCategoryTabs()
    }

    public func refreshThemeColors() {
        backgroundColor = KeyboardTheme.touchCaptureClear
        morePanel.backgroundColor = KeyboardTheme.panelOverlaySurface
        moreSidebar.backgroundColor = KeyboardTheme.separatorColor
        moreBottomBar.backgroundColor = KeyboardTheme.separatorColor
        moreBackButton.setTitleColor(KeyboardTheme.primaryText, for: .normal)
        moreBackspaceButton.refreshThemeColors()
        updateLockIcon()
        updateMoreCategoryTabs()
        for sub in compactContainer.subviews {
            if let btn = sub as? KeyCapButton { btn.refreshThemeColors() }
        }
        refreshWidthModeLabels()
        if isShowingMorePanel { rebuildMoreSymbolGrid() }
    }

    public func updateReturnKey(type: UIReturnKeyType) {
        let (title, useAccent) = QwertyKeyboardView.returnKeyPresentation(for: type)
        returnButton.primaryTitle = title
        returnButton.keyStyle = useAccent ? .accent : .function
    }

    public func setMorePanelVisible(_ visible: Bool) {
        isShowingMorePanel = visible
        morePanel.isHidden = !visible
        if visible {
            rebuildMoreSymbolGrid()
        }
    }

    private func updateLockIcon() {
        let icon = isMorePanelLocked ? "lock" : "lock.open"
        moreLockButton.setImage(
            UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)),
            for: .normal
        )
        moreLockButton.tintColor = isMorePanelLocked ? KeyboardTheme.primaryText : KeyboardTheme.mutedText
    }

    private func refreshWidthModeLabels() {
        for (btn, pair) in zip(topStripButtons, topStripPairs) {
            btn.primaryTitle = isFullWidth ? pair.full : pair.half
        }
        let displayRow2 = ["~", "/", ":", ";", "(", ")", "@", "“", "”"]
        for (idx, btn) in row2Buttons.enumerated() {
            btn.primaryTitle = isFullWidth ? displayRow2[idx] : row2Pairs[idx].half
        }
        for (btn, pair) in zip(row3Buttons, row3Pairs) {
            btn.primaryTitle = isFullWidth ? pair.full : pair.half
        }
        dotButton.primaryTitle = isFullWidth ? "。" : "."

        let attr = NSMutableAttributedString()
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: KeyboardTheme.primaryText
        ]
        let inactiveAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: KeyboardTheme.mutedText
        ]
        if isFullWidth {
            attr.append(NSAttributedString(string: "全", attributes: activeAttrs))
            attr.append(NSAttributedString(string: "/半", attributes: inactiveAttrs))
        } else {
            attr.append(NSAttributedString(string: "半", attributes: activeAttrs))
            attr.append(NSAttributedString(string: "/全", attributes: inactiveAttrs))
        }
        widthModeButton.primaryAttributedTitle = attr
    }

    private func updateMoreCategoryTabs() {
        for btn in moreSidebarButtons {
            let selected = (btn.tag == selectedCategory.rawValue)
            btn.backgroundColor = selected ? KeyboardTheme.keyNormalFill : .clear
            btn.setTitleColor(selected ? KeyboardTheme.primaryText : KeyboardTheme.mutedText, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 15, weight: selected ? .medium : .regular)
        }
    }

    private func rebuildMoreSymbolGrid() {
        moreGridContainer.subviews.forEach { $0.removeFromSuperview() }
        let w = moreScrollView.bounds.width
        guard w > 0 else { return }
        lastMoreGridWidth = w

        let items = selectedCategory.items
        let cols = 4
        let cellW = w / CGFloat(cols)
        let cellH: CGFloat = 46
        let divColor = KeyboardTheme.separatorColor

        for (idx, symbol) in items.enumerated() {
            let row = idx / cols
            let col = idx % cols
            let btn = UIButton(type: .custom)
            btn.frame = CGRect(x: CGFloat(col) * cellW, y: CGFloat(row) * cellH, width: cellW, height: cellH)
            btn.setTitle(symbol, for: .normal)
            btn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
            btn.setTitleColor(KeyboardTheme.mutedText, for: .highlighted)
            btn.titleLabel?.font = .systemFont(ofSize: symbol.count > 2 ? 13 : 17.5, weight: .regular)
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.7
            btn.tag = idx
            btn.addTarget(self, action: #selector(handleMoreSymbolTap(_:)), for: .touchUpInside)
            moreGridContainer.addSubview(btn)

            // Adaptive hairline right & bottom dividers (visible in BOTH Light Glass and Dark Glass!)
            if col < cols - 1 {
                let vLine = UIView(frame: CGRect(x: cellW - 0.5, y: 0, width: 0.5, height: cellH))
                vLine.backgroundColor = divColor
                vLine.isUserInteractionEnabled = false
                btn.addSubview(vLine)
            }
            let hLine = UIView(frame: CGRect(x: 0, y: cellH - 0.5, width: cellW, height: 0.5))
            hLine.backgroundColor = divColor
            hLine.isUserInteractionEnabled = false
            btn.addSubview(hLine)
        }

        let totalRows = Int(ceil(Double(items.count) / Double(cols)))
        let contentH = max(CGFloat(totalRows) * cellH, moreScrollView.bounds.height)
        moreGridContainer.frame = CGRect(x: 0, y: 0, width: w, height: contentH)
        moreScrollView.contentSize = CGSize(width: w, height: contentH)
        moreScrollView.setContentOffset(.zero, animated: false)
    }

    @objc private func handleMoreSymbolTap(_ sender: UIButton) {
        let items = selectedCategory.items
        guard sender.tag >= 0 && sender.tag < items.count else { return }
        onInsertSymbol?(items[sender.tag])
        if !isMorePanelLocked {
            setMorePanelVisible(false)
            onSwitchToQwerty?()
        }
    }

    @objc private func handleCategoryTabTap(_ sender: UIButton) {
        guard let cat = MoreCategory(rawValue: sender.tag) else { return }
        selectedCategory = cat
        updateMoreCategoryTabs()
        rebuildMoreSymbolGrid()
    }

    @objc private func handleCloseMorePanel() {
        setMorePanelVisible(false)
    }

    @objc private func handleToggleLock() {
        isMorePanelLocked.toggle()
        updateLockIcon()
    }

    // MARK: - Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        let totalW = bounds.width
        let totalH = bounds.height
        guard totalW > 0 && totalH > 0 else { return }

        compactContainer.frame = bounds
        morePanel.frame = bounds

        let sidePad: CGFloat = 4
        let topPad: CGFloat = 4
        let bottomPad: CGFloat = 4
        let hGap = KeyboardTheme.keyHorizontalGap
        let vGap: CGFloat = 7.5

        let usableW = totalW - sidePad * 2
        let topStripH: CGFloat = 38
        let remainingH = max(176, totalH - topPad - bottomPad - topStripH - vGap)
        let rowH = min(47.0, max(40.0, floor((remainingH - vGap * 3) / 4.0)))
        let rowGap = max(5.0, min(10.0, floor((remainingH - rowH * 4.0) / 3.0)))

        // Borderless floating top strip (% & 、 …… 「 」 \ ×)
        let stripKeyW = usableW / CGFloat(topStripButtons.count)
        for (i, btn) in topStripButtons.enumerated() {
            btn.frame = CGRect(x: sidePad + CGFloat(i) * stripKeyW, y: topPad, width: stripKeyW, height: topStripH)
        }

        // Row 1 (1–0)
        let r1Y = topPad + topStripH + vGap
        let r1KeyW = (usableW - hGap * 9) / 10.0
        for (i, btn) in row1Buttons.enumerated() {
            btn.frame = CGRect(x: sidePad + CGFloat(i) * (r1KeyW + hGap), y: r1Y, width: r1KeyW, height: rowH)
        }

        // Row 2 (~ / : ; ( ) @ “ ”)
        let r2Y = r1Y + rowH + rowGap
        let r2Inset = floor((r1KeyW + hGap) * 0.45)
        let r2UsableW = usableW - r2Inset * 2
        let r2KeyW = (r2UsableW - hGap * 8) / 9.0
        for (i, btn) in row2Buttons.enumerated() {
            btn.frame = CGRect(x: sidePad + r2Inset + CGFloat(i) * (r2KeyW + hGap), y: r2Y, width: r2KeyW, height: rowH)
        }

        // Row 3 (更多 | - _ # ? ! ， 。 | ⌫)
        let r3Y = r2Y + rowH + rowGap
        let sideFuncW = floor(r1KeyW * 1.38)
        let sideGap: CGFloat = 6.5
        moreButton.frame = CGRect(x: sidePad, y: r3Y, width: sideFuncW, height: rowH)
        backspaceButton.frame = CGRect(x: totalW - sidePad - sideFuncW, y: r3Y, width: sideFuncW, height: rowH)

        let r3Start = sidePad + sideFuncW + sideGap
        let r3TotalW = usableW - (sideFuncW + sideGap) * 2
        let r3KeyW = (r3TotalW - hGap * 6) / 7.0
        for (i, btn) in row3Buttons.enumerated() {
            btn.frame = CGRect(x: r3Start + CGFloat(i) * (r3KeyW + hGap), y: r3Y, width: r3KeyW, height: rowH)
        }

        // Row 4 (ABC | 123 | . | 空格 | 全/半 | 回车)
        let r4Y = r3Y + rowH + rowGap
        let r4UsableW = usableW - hGap * 5
        let ratios: [CGFloat] = [0.125, 0.120, 0.105, 0.310, 0.140, 0.200]
        let r4Buttons = [abcButton, numpadButton, dotButton, spaceButton, widthModeButton, returnButton]
        var curX = sidePad
        for (idx, btn) in r4Buttons.enumerated() {
            let w = (idx == r4Buttons.count - 1) ? (totalW - sidePad - curX) : floor(r4UsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: r4Y, width: w, height: rowH)
            curX += w + hGap
        }

        // "更多" panel layout matching Screenshot 4
        let bottomBarH: CGFloat = 44
        let contentH = totalH - bottomBarH
        let sidebarW = floor(totalW * 0.22)

        moreSidebar.frame = CGRect(x: 0, y: 0, width: sidebarW, height: contentH)
        let tabH = contentH / CGFloat(moreSidebarButtons.count)
        for (i, btn) in moreSidebarButtons.enumerated() {
            btn.frame = CGRect(x: 0, y: CGFloat(i) * tabH, width: sidebarW, height: tabH)
        }

        moreScrollView.frame = CGRect(x: sidebarW, y: 0, width: totalW - sidebarW, height: contentH)
        moreBottomBar.frame = CGRect(x: 0, y: contentH, width: totalW, height: bottomBarH)
        moreBackButton.frame = CGRect(x: 0, y: 0, width: sidebarW, height: bottomBarH)
        moreLockButton.frame = CGRect(x: (totalW - 60) * 0.5, y: 0, width: 60, height: bottomBarH)
        moreBackspaceButton.frame = CGRect(x: totalW - 68, y: 0, width: 64, height: bottomBarH)

        if isShowingMorePanel && abs(moreScrollView.bounds.width - lastMoreGridWidth) > 0.5 {
            rebuildMoreSymbolGrid()
        }
    }
}
