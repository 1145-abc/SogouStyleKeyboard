import UIKit

/// Companion Symbol Page with Full/Half-width switch and "更多" categorized panel (常用/中文/英文/网络).
/// Compact layout contains:
/// - Top bar: % & 、 …… 「 」 \ ×
/// - Row 1: 1 2 3 4 5 6 7 8 9 0
/// - Row 2: ~ / : ; ( ) @ “ ”
/// - Row 3: 更多 | - _ # ? ! ， 。 | ⌫
/// - Row 4: ABC | 123 | . | 空格 | 全/半 | 回车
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
        case internet

        var title: String {
            switch self {
            case .common: return "常用"
            case .chinese: return "中文"
            case .english: return "英文"
            case .internet: return "网络"
            }
        }

        var items: [String] {
            switch self {
            case .common:
                return [
                    "，", "。", "？", "！", "、", "：", "；", "……",
                    "“", "”", "‘", "’", "（", "）", "【", "】",
                    "《", "》", "「", "」", "—", "~", "·", "@",
                    "#", "%", "&", "*", "+", "-", "=", "×",
                    "÷", "/", "\\", "|", "^", "_", "$", "¥",
                    "€", "£", "°", "℃", "±", "≠", "≈", "√"
                ]
            case .chinese:
                return [
                    "，", "。", "、", "；", "：", "？", "！", "……",
                    "——", "·", "“", "”", "‘", "’", "（", "）",
                    "【", "】", "《", "》", "〈", "〉", "「", "」",
                    "『", "』", "〔", "〕", "〖", "〗", "～", "￥",
                    "※", "●", "○", "★", "☆", "◆", "◇", "■",
                    "□", "▲", "△", "▼", "▽", "①", "②", "③"
                ]
            case .english:
                return [
                    ",", ".", "?", "!", ":", ";", "'", "\"",
                    "(", ")", "[", "]", "{", "}", "<", ">",
                    "-", "_", "+", "=", "*", "/", "\\", "|",
                    "~", "`", "@", "#", "$", "%", "^", "&",
                    "...", "->", "=>", "::", "==", "!=", "<=", ">=",
                    "&&", "||", "++", "--", "/*", "*/", "//", "§"
                ]
            case .internet:
                return [
                    "@", "#", "www.", ".com", ".cn", ".org", ".net", ".io",
                    "https://", "http://", "@qq.com", "@gmail.com", "@163.com", "@icloud.com",
                    "→", "←", "↑", "↓", "↔", "✓", "✗", "★",
                    "♥", "♪", "⚡", "✨", "🔥", "👍", "😂", "🙏",
                    "^_^", "QAQ", "Orz", "TvT", ">_<", "O_O", "(=^･ω･^=)", "(╯°□°）╯",
                    "¯\\_(ツ)_/¯", "(｡•́︿•̀｡)", "(๑•̀ㅂ•́)و✧", "(*^▽^*)"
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

    // "更多" categorized overlay panel
    private let morePanel = UIView()
    private let moreTabsStack = UIStackView()
    private var moreTabButtons: [UIButton] = []
    private let moreCloseButton = UIButton(type: .system)
    private let moreBackspaceButton = KeyCapButton()
    private let moreScrollView = UIScrollView()
    private let moreGridContainer = UIView()

    private var isFullWidth: Bool = KeyboardSettings.shared.fullWidthSymbols
    private var isShowingMorePanel: Bool = false
    private var selectedCategory: MoreCategory = .common

    public override init(frame: CGRect) {
        super.init(frame: frame)
        buildCompactPage()
        buildMorePanel()
        refreshWidthModeLabels()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildCompactPage()
        buildMorePanel()
        refreshWidthModeLabels()
    }

    private func buildCompactPage() {
        addSubview(compactContainer)

        topStripButtons = topStripPairs.enumerated().map { idx, pair in
            let btn = KeyCapButton()
            btn.keyStyle = .compactChip
            btn.showsPopup = false
            btn.primaryTitle = pair.full
            btn.primaryFont = .systemFont(ofSize: 16, weight: .regular)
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
            btn.showsPopup = true
            btn.primaryTitle = digit
            btn.primaryFont = .systemFont(ofSize: 19, weight: .regular)
            btn.onTap = { [weak self] in self?.onInsertSymbol?(digit) }
            compactContainer.addSubview(btn)
            return btn
        }

        row2Buttons = row2Pairs.enumerated().map { idx, _ in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = true
            btn.primaryFont = .systemFont(ofSize: 18, weight: .regular)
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
        moreButton.primaryFont = .systemFont(ofSize: 14, weight: .medium)
        moreButton.onTap = { [weak self] in self?.setMorePanelVisible(true) }
        compactContainer.addSubview(moreButton)

        row3Buttons = row3Pairs.enumerated().map { idx, _ in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = true
            btn.primaryFont = .systemFont(ofSize: 18, weight: .regular)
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
        backspaceButton.primaryTitle = "⌫"
        backspaceButton.primaryFont = .systemFont(ofSize: 18, weight: .medium)
        backspaceButton.onTap = { [weak self] in self?.onBackspaceTap?() }
        backspaceButton.onRepeatTick = { [weak self] in self?.onBackspaceRepeat?() }
        backspaceButton.onBackspaceSwipeStart = { [weak self] in self?.onBackspaceSwipeStart?() }
        backspaceButton.onBackspaceSwipeDelta = { [weak self] steps in self?.onBackspaceSwipeDelta?(steps) }
        backspaceButton.onBackspaceSwipeEnd = { [weak self] total in self?.onBackspaceSwipeEnd?(total) }
        compactContainer.addSubview(backspaceButton)

        // Bottom row: ABC | 123 | . | 空格 | 全/半 | 回车
        abcButton.keyStyle = .function
        abcButton.showsPopup = false
        abcButton.primaryTitle = "ABC"
        abcButton.primaryFont = .systemFont(ofSize: 14.5, weight: .medium)
        abcButton.onTap = { [weak self] in self?.onSwitchToQwerty?() }
        compactContainer.addSubview(abcButton)

        numpadButton.keyStyle = .function
        numpadButton.showsPopup = false
        numpadButton.primaryTitle = "123"
        numpadButton.primaryFont = .systemFont(ofSize: 14.5, weight: .medium)
        numpadButton.onTap = { [weak self] in self?.onSwitchToNumpad?() }
        compactContainer.addSubview(numpadButton)

        dotButton.keyStyle = .regular
        dotButton.showsPopup = true
        dotButton.primaryTitle = "."
        dotButton.primaryFont = .systemFont(ofSize: 20, weight: .medium)
        dotButton.onTap = { [weak self] in
            guard let self = self else { return }
            self.onInsertSymbol?(self.isFullWidth ? "。" : ".")
        }
        compactContainer.addSubview(dotButton)

        spaceButton.keyStyle = .regular
        spaceButton.showsPopup = false
        spaceButton.primaryTitle = "空格"
        spaceButton.primaryFont = .systemFont(ofSize: 14.5, weight: .regular)
        spaceButton.onTap = { [weak self] in self?.onSpaceTap?() }
        compactContainer.addSubview(spaceButton)

        widthModeButton.keyStyle = .function
        widthModeButton.showsPopup = false
        widthModeButton.primaryFont = .systemFont(ofSize: 14, weight: .medium)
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
        returnButton.primaryFont = .systemFont(ofSize: 15, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        compactContainer.addSubview(returnButton)
    }

    private func buildMorePanel() {
        morePanel.isHidden = true
        morePanel.backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.94)
        addSubview(morePanel)

        moreTabsStack.axis = .horizontal
        moreTabsStack.distribution = .fillEqually
        moreTabsStack.spacing = 6
        morePanel.addSubview(moreTabsStack)

        moreTabButtons = MoreCategory.allCases.map { category in
            let btn = UIButton(type: .system)
            btn.tag = category.rawValue
            btn.setTitle(category.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .semibold)
            btn.layer.cornerRadius = 7
            btn.addTarget(self, action: #selector(handleCategoryTabTap(_:)), for: .touchUpInside)
            moreTabsStack.addArrangedSubview(btn)
            return btn
        }

        moreCloseButton.setTitle("返回", for: .normal)
        moreCloseButton.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .medium)
        moreCloseButton.setTitleColor(KeyboardTheme.primaryText, for: .normal)
        moreCloseButton.backgroundColor = KeyboardTheme.keyFunctionFill
        moreCloseButton.layer.cornerRadius = 7
        moreCloseButton.addTarget(self, action: #selector(handleCloseMorePanel), for: .touchUpInside)
        morePanel.addSubview(moreCloseButton)

        moreBackspaceButton.keyStyle = .function
        moreBackspaceButton.behavior = .backspace
        moreBackspaceButton.showsPopup = false
        moreBackspaceButton.primaryTitle = "⌫"
        moreBackspaceButton.primaryFont = .systemFont(ofSize: 17, weight: .medium)
        moreBackspaceButton.onTap = { [weak self] in self?.onBackspaceTap?() }
        moreBackspaceButton.onRepeatTick = { [weak self] in self?.onBackspaceRepeat?() }
        moreBackspaceButton.onBackspaceSwipeStart = { [weak self] in self?.onBackspaceSwipeStart?() }
        moreBackspaceButton.onBackspaceSwipeDelta = { [weak self] steps in self?.onBackspaceSwipeDelta?(steps) }
        moreBackspaceButton.onBackspaceSwipeEnd = { [weak self] total in self?.onBackspaceSwipeEnd?(total) }
        morePanel.addSubview(moreBackspaceButton)

        moreScrollView.showsVerticalScrollIndicator = true
        moreScrollView.alwaysBounceVertical = true
        morePanel.addSubview(moreScrollView)
        moreScrollView.addSubview(moreGridContainer)

        updateMoreCategoryTabs()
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

    private func refreshWidthModeLabels() {
        for (btn, pair) in zip(topStripButtons, topStripPairs) {
            btn.primaryTitle = isFullWidth ? pair.full : pair.half
        }
        // Row 2 always displays user-specified symbols clearly (~ / : ; ( ) @ “ ”), adapting output by 全/半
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
            .font: UIFont.systemFont(ofSize: 14.5, weight: .semibold),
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
        for btn in moreTabButtons {
            let selected = (btn.tag == selectedCategory.rawValue)
            btn.backgroundColor = selected ? KeyboardTheme.keyAccentFill : KeyboardTheme.keyFunctionFill
            btn.setTitleColor(selected ? .white : KeyboardTheme.secondaryHintText, for: .normal)
        }
    }

    private func rebuildMoreSymbolGrid() {
        moreGridContainer.subviews.forEach { $0.removeFromSuperview() }
        let w = moreScrollView.bounds.width
        guard w > 0 else { return }

        let items = selectedCategory.items
        let cols: Int = (selectedCategory == .internet) ? 4 : 6
        let pad: CGFloat = 6
        let gap: CGFloat = 6
        let cellW = (w - pad * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let cellH: CGFloat = 40

        for (idx, symbol) in items.enumerated() {
            let row = idx / cols
            let col = idx % cols
            let btn = KeyCapButton()
            btn.frame = CGRect(
                x: pad + CGFloat(col) * (cellW + gap),
                y: pad + CGFloat(row) * (cellH + gap),
                width: cellW,
                height: cellH
            )
            btn.keyStyle = .regular
            btn.showsPopup = false
            btn.primaryTitle = symbol
            btn.primaryFont = .systemFont(ofSize: selectedCategory == .internet ? 13.5 : 17.5, weight: .regular)
            btn.onTap = { [weak self] in
                self?.onInsertSymbol?(symbol)
            }
            moreGridContainer.addSubview(btn)
        }

        let totalRows = Int(ceil(Double(items.count) / Double(cols)))
        let contentH = max(pad * 2 + CGFloat(totalRows) * cellH + CGFloat(max(0, totalRows - 1)) * gap, moreScrollView.bounds.height)
        moreGridContainer.frame = CGRect(x: 0, y: 0, width: w, height: contentH)
        moreScrollView.contentSize = CGSize(width: w, height: contentH)
        moreScrollView.setContentOffset(.zero, animated: false)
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

    // MARK: - Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        let totalW = bounds.width
        let totalH = bounds.height
        guard totalW > 0 && totalH > 0 else { return }

        compactContainer.frame = bounds
        morePanel.frame = bounds

        let sidePad: CGFloat = 4
        let topPad: CGFloat = 5
        let bottomPad: CGFloat = 5
        let hGap = KeyboardTheme.keyHorizontalGap
        let vGap: CGFloat = 6.5

        let usableW = totalW - sidePad * 2
        let topStripH: CGFloat = 36
        let remainingH = totalH - topPad - bottomPad - topStripH - vGap * 4
        let rowH = floor(remainingH / 4.0)

        // Top Strip (% & 、 …… 「 」 \ ×)
        let stripKeyW = (usableW - hGap * CGFloat(topStripButtons.count - 1)) / CGFloat(topStripButtons.count)
        for (i, btn) in topStripButtons.enumerated() {
            let x = sidePad + CGFloat(i) * (stripKeyW + hGap)
            btn.frame = CGRect(x: x, y: topPad, width: stripKeyW, height: topStripH)
        }

        // Row 1 (1–0)
        let r1Y = topPad + topStripH + vGap
        let r1KeyW = (usableW - hGap * 9) / 10.0
        for (i, btn) in row1Buttons.enumerated() {
            let x = sidePad + CGFloat(i) * (r1KeyW + hGap)
            btn.frame = CGRect(x: x, y: r1Y, width: r1KeyW, height: rowH)
        }

        // Row 2 (~ / : ; ( ) @ “ ”)
        let r2Y = r1Y + rowH + vGap
        let r2Inset = floor((r1KeyW + hGap) * 0.45)
        let r2UsableW = usableW - r2Inset * 2
        let r2KeyW = (r2UsableW - hGap * 8) / 9.0
        for (i, btn) in row2Buttons.enumerated() {
            let x = sidePad + r2Inset + CGFloat(i) * (r2KeyW + hGap)
            btn.frame = CGRect(x: x, y: r2Y, width: r2KeyW, height: rowH)
        }

        // Row 3 (更多 | - _ # ? ! ， 。 | ⌫)
        let r3Y = r2Y + rowH + vGap
        let sideFuncW = floor(r1KeyW * 1.38)
        let sideGap: CGFloat = 6
        moreButton.frame = CGRect(x: sidePad, y: r3Y, width: sideFuncW, height: rowH)
        backspaceButton.frame = CGRect(x: totalW - sidePad - sideFuncW, y: r3Y, width: sideFuncW, height: rowH)

        let r3Start = sidePad + sideFuncW + sideGap
        let r3TotalW = usableW - (sideFuncW + sideGap) * 2
        let r3KeyW = (r3TotalW - hGap * 6) / 7.0
        for (i, btn) in row3Buttons.enumerated() {
            let x = r3Start + CGFloat(i) * (r3KeyW + hGap)
            btn.frame = CGRect(x: x, y: r3Y, width: r3KeyW, height: rowH)
        }

        // Row 4 (ABC | 123 | . | 空格 | 全/半 | 回车)
        let r4Y = r3Y + rowH + vGap
        let r4UsableW = usableW - hGap * 5
        let ratios: [CGFloat] = [0.130, 0.125, 0.105, 0.300, 0.150, 0.190]
        let r4Buttons = [abcButton, numpadButton, dotButton, spaceButton, widthModeButton, returnButton]
        var curX = sidePad
        for (idx, btn) in r4Buttons.enumerated() {
            let w = (idx == r4Buttons.count - 1) ? (totalW - sidePad - curX) : floor(r4UsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: r4Y, width: w, height: rowH)
            curX += w + hGap
        }

        // Layout "更多" categorized overlay panel
        let headerH: CGFloat = 38
        let closeW: CGFloat = 56
        let delW: CGFloat = 46
        let tabsW = usableW - closeW - delW - 12
        moreTabsStack.frame = CGRect(x: sidePad, y: 6, width: tabsW, height: headerH - 4)
        moreBackspaceButton.frame = CGRect(x: sidePad + tabsW + 6, y: 6, width: delW, height: headerH - 4)
        moreCloseButton.frame = CGRect(x: totalW - sidePad - closeW, y: 6, width: closeW, height: headerH - 4)
        moreScrollView.frame = CGRect(x: 0, y: headerH + 6, width: totalW, height: totalH - headerH - 8)
        if isShowingMorePanel {
            rebuildMoreSymbolGrid()
        }
    }
}
