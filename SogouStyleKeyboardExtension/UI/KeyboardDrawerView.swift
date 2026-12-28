import UIKit

/// Hamster-style minimal 2x4 integrated function drawer triggered by the single left icon on CandidateBar.
/// Keeps the main keyboard ultra-clean while exposing all switches, handwriting, and preset phrases in 1 tap.
public final class KeyboardDrawerView: UIView {

    public enum DrawerAction: Int, CaseIterable {
        case cycleScheme = 0
        case handwritingPanel
        case overlayHandwriting
        case presetPhrases
        case fuzzyPinyin
        case backspaceMode
        case swipeDownToggle
        case heightPreset
    }

    public var onAction: ((DrawerAction) -> Void)?
    public var onInsertPresetPhrase: ((String) -> Void)?
    public var onClose: (() -> Void)?

    private var tileButtons: [DrawerTileButton] = []
    private let phrasesContainer = UIView()
    private let phrasesScroll = UIScrollView()
    private let phrasesBackButton = UIButton(type: .system)
    private var isShowingPhrases = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 0.94)

        for action in DrawerAction.allCases {
            let tile = DrawerTileButton()
            tile.tag = action.rawValue
            tile.addTarget(self, action: #selector(handleTileTap(_:)), for: .touchUpInside)
            addSubview(tile)
            tileButtons.append(tile)
        }

        // Preset phrases sub-view (常用语)
        phrasesContainer.isHidden = true
        phrasesContainer.backgroundColor = backgroundColor
        addSubview(phrasesContainer)

        phrasesBackButton.setTitle("‹ 返回功能页", for: .normal)
        phrasesBackButton.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .medium)
        phrasesBackButton.setTitleColor(KeyboardTheme.candidateAccent, for: .normal)
        phrasesBackButton.contentHorizontalAlignment = .left
        phrasesBackButton.addTarget(self, action: #selector(handlePhrasesBack), for: .touchUpInside)
        phrasesContainer.addSubview(phrasesBackButton)

        phrasesScroll.alwaysBounceVertical = true
        phrasesContainer.addSubview(phrasesScroll)

        refreshState(isHandwritingPanel: false, isOverlayEnabled: false)
    }

    public func refreshState(isHandwritingPanel: Bool, isOverlayEnabled: Bool) {
        let cfg = CustomConfigStore.shared.config
        let scheme = KeyboardSettings.shared.pinyinScheme
        let fuzzy = KeyboardSettings.shared.fuzzyPinyinEnabled

        let specs: [(icon: String, title: String, active: Bool)] = [
            ("square.and.pencil", "方案·\(scheme.shortName)", scheme.isShuangpin),
            ("scribble.variable", isHandwritingPanel ? "返回26键" : "手写板", isHandwritingPanel),
            ("hand.draw", isOverlayEnabled ? "叠写·开" : "键盘叠写", isOverlayEnabled),
            ("text.bubble", "常用语", false),
            ("waveform", fuzzy ? "模糊音·开" : "模糊音·关", fuzzy),
            ("delete.left", cfg.backspaceSwipeMode == .slideFastDelete ? "左滑快删" : "左滑删句", false),
            ("arrow.down.to.line", cfg.enableSwipeDown ? "下划·开" : "下划·关", cfg.enableSwipeDown),
            ("arrow.up.and.down", "高度·\(cfg.heightPreset.displayName)", false)
        ]

        for (tile, spec) in zip(tileButtons, specs) {
            tile.configure(iconName: spec.icon, title: spec.title, isActive: spec.active)
        }
    }

    public func showPresetPhrasesList() {
        isShowingPhrases = true
        phrasesContainer.isHidden = false
        rebuildPhrasesList()
    }

    public func resetToGrid() {
        isShowingPhrases = false
        phrasesContainer.isHidden = true
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        let padX: CGFloat = 18
        let padY: CGFloat = 16
        let hGap: CGFloat = 12
        let vGap: CGFloat = 14
        let cols = 4
        let rows = 2

        let tileW = (w - padX * 2 - hGap * CGFloat(cols - 1)) / CGFloat(cols)
        let tileH = min((h - padY * 2 - vGap * CGFloat(rows - 1)) / CGFloat(rows), 84)
        let totalGridH = tileH * CGFloat(rows) + vGap * CGFloat(rows - 1)
        let startY = max(padY, (h - totalGridH) * 0.5)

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

        phrasesContainer.frame = bounds
        phrasesBackButton.frame = CGRect(x: 14, y: 6, width: 120, height: 30)
        phrasesScroll.frame = CGRect(x: 0, y: 38, width: w, height: max(0, h - 42))
        if isShowingPhrases {
            rebuildPhrasesList()
        }
    }

    private func rebuildPhrasesList() {
        phrasesScroll.subviews.forEach { $0.removeFromSuperview() }
        let w = phrasesScroll.bounds.width
        guard w > 0 else { return }

        let phrases = CustomConfigStore.shared.config.customPhrases
        let pad: CGFloat = 12
        let gap: CGFloat = 8
        let rowH: CGFloat = 40
        var y: CGFloat = 4

        for (idx, entry) in phrases.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.frame = CGRect(x: pad, y: y, width: w - pad * 2, height: rowH)
            btn.backgroundColor = UIColor(white: 1.0, alpha: 0.10)
            btn.layer.cornerRadius = 9
            btn.contentHorizontalAlignment = .left
            btn.setTitle("   [\(entry.code)]  \(entry.text)", for: .normal)
            btn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 14.5)
            btn.titleLabel?.lineBreakMode = .byTruncatingTail
            btn.addTarget(self, action: #selector(handlePhraseTap(_:)), for: .touchUpInside)
            phrasesScroll.addSubview(btn)
            y += rowH + gap
        }

        phrasesScroll.contentSize = CGSize(width: w, height: max(y + 8, phrasesScroll.bounds.height))
    }

    @objc private func handleTileTap(_ sender: DrawerTileButton) {
        guard let action = DrawerAction(rawValue: sender.tag) else { return }
        if action == .presetPhrases {
            showPresetPhrasesList()
        } else {
            onAction?(action)
        }
    }

    @objc private func handlePhrasesBack() {
        resetToGrid()
    }

    @objc private func handlePhraseTap(_ sender: UIButton) {
        let phrases = CustomConfigStore.shared.config.customPhrases
        guard sender.tag >= 0 && sender.tag < phrases.count else { return }
        onInsertPresetPhrase?(phrases[sender.tag].text)
        resetToGrid()
        onClose?()
    }
}

private final class DrawerTileButton: UIControl {
    private let cardView = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    override var isHighlighted: Bool {
        didSet {
            cardView.alpha = isHighlighted ? 0.65 : 1.0
        }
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
            cardView.backgroundColor = UIColor(red: 0.95, green: 0.42, blue: 0.10, alpha: 0.24)
            iconView.tintColor = KeyboardTheme.candidateAccent
            titleLabel.textColor = KeyboardTheme.candidateAccent
        } else {
            cardView.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
            iconView.tintColor = UIColor(white: 0.92, alpha: 1.0)
            titleLabel.textColor = UIColor(white: 0.72, alpha: 1.0)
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
