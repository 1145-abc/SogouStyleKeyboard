import UIKit

/// Ultra-clean, ZERO-ANIMATION candidate & prediction bar:
/// - Uses `UIButton(type: .custom)` + `UIView.performWithoutAnimation` so words snap instantly with zero blink/fade!
/// - Adjustable candidate font size, composing font size, and bar height (Hamster-style)
/// - Single compact left icon (drawer toggle) + right expand/dismiss icon
public final class CandidateBarView: UIView {

    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onToggleDrawer: (() -> Void)?
    public var onToggleExpandCandidates: (() -> Void)?
    public var onDismissKeyboard: (() -> Void)?

    private let menuButton = UIButton(type: .custom)
    private let composingLabel = UILabel()
    private let scrollView = UIScrollView()
    private let rightButton = UIButton(type: .custom)
    private let bottomSeparator = UIView()

    private let maxPooledButtons = 24
    private var pooledButtons: [UIButton] = []

    private var candidates: [Candidate] = []
    private var isExpanded: Bool = false
    private var isDrawerOpen: Bool = false
    private var isShowingPredictions: Bool = true
    private var isOverlayActive: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        backgroundColor = .clear

        menuButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.85)
        menuButton.setImage(
            UIImage(systemName: "chevron.down.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)),
            for: .normal
        )
        menuButton.addTarget(self, action: #selector(handleMenuTap), for: .touchUpInside)
        addSubview(menuButton)

        composingLabel.font = .systemFont(ofSize: CustomConfigStore.shared.config.composingFontSize, weight: .regular)
        composingLabel.textColor = KeyboardTheme.secondaryHintText
        composingLabel.lineBreakMode = .byTruncatingHead
        composingLabel.isHidden = true
        addSubview(composingLabel)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        addSubview(scrollView)

        for i in 0..<maxPooledButtons {
            let btn = UIButton(type: .custom)
            btn.tag = i
            btn.isHidden = true
            btn.adjustsImageWhenHighlighted = false
            btn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
            btn.setTitleColor(KeyboardTheme.mutedText, for: .highlighted)
            btn.addTarget(self, action: #selector(handleCandidateTap(_:)), for: .touchUpInside)
            scrollView.addSubview(btn)
            pooledButtons.append(btn)
        }

        rightButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.75)
        rightButton.setImage(
            UIImage(systemName: "keyboard.chevron.compact.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)),
            for: .normal
        )
        rightButton.addTarget(self, action: #selector(handleRightTap), for: .touchUpInside)
        addSubview(rightButton)

        bottomSeparator.backgroundColor = KeyboardTheme.separatorColor.withAlphaComponent(0.05)
        addSubview(bottomSeparator)
    }

    public func applyThemeAndTypography() {
        UIView.performWithoutAnimation {
            let cfg = CustomConfigStore.shared.config
            composingLabel.font = .systemFont(ofSize: max(10, min(16, cfg.composingFontSize)), weight: .regular)
            composingLabel.textColor = KeyboardTheme.secondaryHintText
            rightButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.75)
            bottomSeparator.backgroundColor = KeyboardTheme.separatorColor.withAlphaComponent(0.05)
            setDrawerOpen(isDrawerOpen, overlayActive: isOverlayActive)
            applyCandidatesToPool()
            layoutPooledCandidateButtons()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        let leftW: CGFloat = 38
        let rightW: CGFloat = 34
        let hasTopStrip = !composingLabel.isHidden

        menuButton.frame = CGRect(x: 4, y: 0, width: leftW, height: h - 1)
        rightButton.frame = CGRect(x: w - rightW - 2, y: 0, width: rightW, height: h - 1)

        if hasTopStrip {
            let compH = max(13, CustomConfigStore.shared.config.composingFontSize + 2)
            composingLabel.frame = CGRect(x: leftW + 6, y: 1, width: w - leftW - rightW - 12, height: compH)
            scrollView.frame = CGRect(x: leftW + 2, y: compH, width: w - leftW - rightW - 6, height: max(20, h - compH - 1))
        } else {
            scrollView.frame = CGRect(x: leftW + 2, y: 0, width: w - leftW - rightW - 6, height: h - 1)
        }

        bottomSeparator.frame = CGRect(x: 14, y: h - 0.5, width: max(0, w - 28), height: 0.5)
        layoutPooledCandidateButtons()
    }

    public func setDrawerOpen(_ open: Bool, overlayActive: Bool) {
        isDrawerOpen = open
        isOverlayActive = overlayActive
        UIView.performWithoutAnimation {
            let iconName = open ? "chevron.up.circle.fill" : (overlayActive ? "pencil.tip.crop.circle.fill" : "chevron.down.circle")
            menuButton.setImage(
                UIImage(systemName: iconName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)),
                for: .normal
            )
            menuButton.tintColor = (open || overlayActive) ? KeyboardTheme.candidateAccent : KeyboardTheme.primaryText.withAlphaComponent(0.82)
        }
    }

    public func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        updateRightIcon()
    }

    public func showStatusMessage(_ message: String) {
        UIView.performWithoutAnimation {
            composingLabel.text = message
            composingLabel.isHidden = false
            setNeedsLayout()
            layoutIfNeeded()
        }
    }

    public func update(with snapshot: EngineSnapshot, languageMode: InputLanguageMode) {
        UIView.performWithoutAnimation {
            candidates = snapshot.candidates
            isShowingPredictions = snapshot.isShowingPredictions

            if !snapshot.composingDisplay.isEmpty {
                composingLabel.text = snapshot.composingDisplay
                composingLabel.isHidden = false
            } else {
                composingLabel.text = nil
                composingLabel.isHidden = true
            }

            applyCandidatesToPool()
            updateRightIcon()
            scrollView.setContentOffset(.zero, animated: false)
            setNeedsLayout()
            layoutIfNeeded()
        }
    }

    public func updateWithHandwritingCandidates(_ hwCandidates: [Candidate], statusHint: String) {
        UIView.performWithoutAnimation {
            candidates = hwCandidates
            isShowingPredictions = false
            composingLabel.text = statusHint
            composingLabel.isHidden = statusHint.isEmpty
            applyCandidatesToPool()
            updateRightIcon()
            scrollView.setContentOffset(.zero, animated: false)
            setNeedsLayout()
            layoutIfNeeded()
        }
    }

    private func applyCandidatesToPool() {
        let count = min(candidates.count, maxPooledButtons)
        let fontSize = max(14.0, min(25.0, CustomConfigStore.shared.config.candidateFontSize))
        let primaryFont = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let regularFont = UIFont.systemFont(ofSize: fontSize, weight: .regular)
        let accentColor = KeyboardTheme.candidateAccent

        for i in 0..<maxPooledButtons {
            let btn = pooledButtons[i]
            if i < count {
                let cand = candidates[i]
                btn.isHidden = false
                btn.setTitle(cand.displayText, for: .normal)
                let isPrimaryFirst = (i == 0 && !isShowingPredictions)
                btn.titleLabel?.font = isPrimaryFirst ? primaryFont : regularFont

                if isPrimaryFirst {
                    btn.setTitleColor(accentColor, for: .normal)
                } else if cand.source == .customPhrase {
                    btn.setTitleColor(UIColor(red: 0.96, green: 0.82, blue: 0.45, alpha: 1.0), for: .normal)
                } else if cand.source == .punctuation {
                    btn.setTitleColor(accentColor, for: .normal)
                } else {
                    btn.setTitleColor(isShowingPredictions ? KeyboardTheme.predictionTint : KeyboardTheme.primaryText, for: .normal)
                }
            } else {
                btn.isHidden = true
            }
        }
    }

    private func layoutPooledCandidateButtons() {
        let h = scrollView.bounds.height
        guard h > 0 else { return }

        let count = min(candidates.count, maxPooledButtons)
        var x: CGFloat = 4
        let gap: CGFloat = 6
        let fontSize = max(14.0, min(25.0, CustomConfigStore.shared.config.candidateFontSize))
        let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)

        for i in 0..<count {
            let btn = pooledButtons[i]
            let title = candidates[i].displayText
            let textW = (title as NSString).size(withAttributes: [.font: font]).width
            let btnW = max(textW + 18, 36)
            btn.frame = CGRect(x: x, y: 0, width: btnW, height: h)
            x += btnW + gap
        }
        scrollView.contentSize = CGSize(width: max(x + 8, scrollView.bounds.width), height: h)
    }

    private func updateRightIcon() {
        UIView.performWithoutAnimation {
            let iconName: String
            if isExpanded {
                iconName = "chevron.up"
            } else if candidates.count > 6 {
                iconName = "chevron.down"
            } else {
                iconName = "keyboard.chevron.compact.down"
            }
            rightButton.setImage(
                UIImage(systemName: iconName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)),
                for: .normal
            )
        }
    }

    @objc private func handleCandidateTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < candidates.count else { return }
        onSelectCandidate?(candidates[idx])
    }

    @objc private func handleMenuTap() {
        onToggleDrawer?()
    }

    @objc private func handleRightTap() {
        if candidates.count > 6 || isExpanded {
            onToggleExpandCandidates?()
        } else {
            onDismissKeyboard?()
        }
    }
}

/// Overlay grid displaying all current candidates when user taps the expand chevron.
public final class ExpandedCandidatesOverlayView: UIView {
    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onClose: (() -> Void)?

    private let scrollView = UIScrollView()
    private let gridContainer = UIView()
    private var candidates: [Candidate] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardTheme.panelOverlaySurface
        scrollView.alwaysBounceVertical = true
        addSubview(scrollView)
        scrollView.addSubview(gridContainer)
    }

    public func refreshThemeColors() {
        backgroundColor = KeyboardTheme.panelOverlaySurface
        rebuildGrid()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    public func setCandidates(_ list: [Candidate]) {
        candidates = list
        rebuildGrid()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        rebuildGrid()
    }

    private func rebuildGrid() {
        gridContainer.subviews.forEach { $0.removeFromSuperview() }
        let w = bounds.width
        guard w > 0 else { return }

        let fontSize = max(15.0, min(23.0, CustomConfigStore.shared.config.candidateFontSize))
        let font = UIFont.systemFont(ofSize: fontSize, weight: .regular)
        let padding: CGFloat = 8
        let gap: CGFloat = 6
        let rowHeight: CGFloat = max(38, fontSize + 18)
        var x = padding
        var y = padding

        for (index, cand) in candidates.enumerated() {
            let textW = (cand.displayText as NSString).size(withAttributes: [.font: font]).width
            let itemW = min(max(textW + 24, 48), w - padding * 2)
            if x + itemW > w - padding {
                x = padding
                y += rowHeight + gap
            }
            let btn = UIButton(type: .custom)
            btn.tag = index
            btn.frame = CGRect(x: x, y: y, width: itemW, height: rowHeight)
            btn.setTitle(cand.displayText, for: .normal)
            btn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
            btn.titleLabel?.font = font
            btn.backgroundColor = KeyboardTheme.keyNormalFill
            btn.layer.cornerRadius = 7
            btn.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            gridContainer.addSubview(btn)
            x += itemW + gap
        }

        let totalHeight = max(y + rowHeight + padding, bounds.height)
        gridContainer.frame = CGRect(x: 0, y: 0, width: w, height: totalHeight)
        scrollView.contentSize = CGSize(width: w, height: totalHeight)
    }

    @objc private func handleTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < candidates.count else { return }
        onSelectCandidate?(candidates[idx])
        onClose?()
    }
}
