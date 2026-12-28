import UIKit

/// Zero-delay UIScrollView so tapping candidate words & predictions fires immediately (0ms instead of 150ms scroll delay)
/// while dragging horizontally still scrolls smoothly!
private final class FastTouchScrollView: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        delaysContentTouches = false
        canCancelContentTouches = true
    }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        return true
    }
}

/// Ultra-clean, ZERO-LAG, ZERO-ANIMATION candidate & prediction bar:
/// - `FastTouchScrollView` (`delaysContentTouches = false`) -> 0ms candidate & prediction taps!
/// - Generous 46pt edge-to-edge hit targets for left drawer icon & right expand/dismiss icon!
/// - Cached SF Symbol icons & measured text widths -> zero allocation / zero `layoutIfNeeded` thrash per keystroke!
public final class CandidateBarView: UIView {

    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onToggleDrawer: (() -> Void)?
    public var onToggleExpandCandidates: (() -> Void)?
    public var onDismissKeyboard: (() -> Void)?

    // Cached SF Symbol images (never re-allocated per keystroke!)
    private static let menuClosedIcon = UIImage(
        systemName: "chevron.down.circle",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.5, weight: .regular)
    )
    private static let menuOpenIcon = UIImage(
        systemName: "chevron.up.circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.5, weight: .regular)
    )
    private static let menuOverlayIcon = UIImage(
        systemName: "pencil.tip.crop.circle.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.5, weight: .regular)
    )
    private static let rightExpandIcon = UIImage(
        systemName: "chevron.down",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.5, weight: .medium)
    )
    private static let rightCollapseIcon = UIImage(
        systemName: "chevron.up",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.5, weight: .medium)
    )
    private static let rightDismissIcon = UIImage(
        systemName: "keyboard.chevron.compact.down",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.5, weight: .medium)
    )

    private let menuButton = UIButton(type: .custom)
    private let composingLabel = UILabel()
    private let scrollView = FastTouchScrollView()
    private let rightButton = UIButton(type: .custom)
    private let bottomSeparator = UIView()

    private let maxPooledButtons = 22
    private var pooledButtons: [UIButton] = []

    private var candidates: [Candidate] = []
    private var isExpanded: Bool = false
    private var isDrawerOpen: Bool = false
    private var isShowingPredictions: Bool = true
    private var isOverlayActive: Bool = false
    private var lastHasTopStrip: Bool = false
    private var lastRightIconMode: Int = -1 // 0=dismiss, 1=expand, 2=collapse

    private var widthCache: [String: CGFloat] = [:]
    private var cachedFontSize: CGFloat = 19.0
    private var cachedPrimaryFont: UIFont = .systemFont(ofSize: 19.0, weight: .medium)
    private var cachedRegularFont: UIFont = .systemFont(ofSize: 19.0, weight: .regular)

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
        menuButton.setImage(Self.menuClosedIcon, for: .normal)
        menuButton.adjustsImageWhenHighlighted = false
        menuButton.addTarget(self, action: #selector(handleIconTouchDown(_:)), for: .touchDown)
        menuButton.addTarget(self, action: #selector(handleIconTouchReset(_:)), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        menuButton.addTarget(self, action: #selector(handleMenuTap), for: .touchUpInside)
        addSubview(menuButton)

        composingLabel.font = .systemFont(ofSize: CustomConfigStore.shared.config.composingFontSize, weight: .regular)
        composingLabel.textColor = KeyboardTheme.secondaryHintText
        composingLabel.lineBreakMode = .byTruncatingHead
        composingLabel.isHidden = true
        composingLabel.isUserInteractionEnabled = false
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

        rightButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.78)
        rightButton.setImage(Self.rightDismissIcon, for: .normal)
        rightButton.adjustsImageWhenHighlighted = false
        rightButton.addTarget(self, action: #selector(handleIconTouchDown(_:)), for: .touchDown)
        rightButton.addTarget(self, action: #selector(handleIconTouchReset(_:)), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        rightButton.addTarget(self, action: #selector(handleRightTap), for: .touchUpInside)
        addSubview(rightButton)

        bottomSeparator.backgroundColor = KeyboardTheme.separatorColor.withAlphaComponent(0.05)
        bottomSeparator.isUserInteractionEnabled = false
        addSubview(bottomSeparator)
    }

    public func applyThemeAndTypography() {
        UIView.performWithoutAnimation {
            let cfg = CustomConfigStore.shared.config
            let newFontSize = max(14.0, min(25.0, cfg.candidateFontSize))
            if abs(newFontSize - cachedFontSize) > 0.1 {
                cachedFontSize = newFontSize
                cachedPrimaryFont = .systemFont(ofSize: newFontSize, weight: .medium)
                cachedRegularFont = .systemFont(ofSize: newFontSize, weight: .regular)
                widthCache.removeAll(keepingCapacity: true)
            }
            composingLabel.font = .systemFont(ofSize: max(10, min(16, cfg.composingFontSize)), weight: .regular)
            composingLabel.textColor = KeyboardTheme.secondaryHintText
            rightButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.78)
            bottomSeparator.backgroundColor = KeyboardTheme.separatorColor.withAlphaComponent(0.05)
            setDrawerOpen(isDrawerOpen, overlayActive: isOverlayActive)
            applyCandidatesToPool()
            layoutPooledCandidateButtons()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        layoutCoreFrames()
        layoutPooledCandidateButtons()
    }

    private func layoutCoreFrames() {
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        // Generous 46pt touch targets on left & right (never missed near curved Liquid Glass corners!)
        let leftW: CGFloat = 46
        let rightW: CGFloat = 46
        let hasTopStrip = !composingLabel.isHidden
        lastHasTopStrip = hasTopStrip

        menuButton.frame = CGRect(x: 0, y: 0, width: leftW, height: h)
        rightButton.frame = CGRect(x: w - rightW, y: 0, width: rightW, height: h)

        if hasTopStrip {
            let compH = max(13, CustomConfigStore.shared.config.composingFontSize + 2)
            composingLabel.frame = CGRect(x: leftW + 2, y: 1, width: max(0, w - leftW - rightW - 4), height: compH)
            scrollView.frame = CGRect(x: leftW - 2, y: compH, width: max(0, w - leftW - rightW + 4), height: max(20, h - compH - 1))
        } else {
            scrollView.frame = CGRect(x: leftW - 2, y: 0, width: max(0, w - leftW - rightW + 4), height: h - 1)
        }

        bottomSeparator.frame = CGRect(x: 14, y: h - 0.5, width: max(0, w - 28), height: 0.5)
    }

    public func setDrawerOpen(_ open: Bool, overlayActive: Bool) {
        isDrawerOpen = open
        isOverlayActive = overlayActive
        UIView.performWithoutAnimation {
            let img = open ? Self.menuOpenIcon : (overlayActive ? Self.menuOverlayIcon : Self.menuClosedIcon)
            menuButton.setImage(img, for: .normal)
            menuButton.tintColor = (open || overlayActive)
                ? KeyboardTheme.candidateAccent
                : KeyboardTheme.primaryText.withAlphaComponent(0.85)
        }
    }

    public func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        updateRightIcon()
    }

    public func showStatusMessage(_ message: String) {
        UIView.performWithoutAnimation {
            let wasHidden = composingLabel.isHidden
            composingLabel.text = message
            composingLabel.isHidden = false
            if wasHidden {
                layoutCoreFrames()
                layoutPooledCandidateButtons()
            }
        }
    }

    public func update(with snapshot: EngineSnapshot, languageMode: InputLanguageMode) {
        UIView.performWithoutAnimation {
            candidates = snapshot.candidates
            isShowingPredictions = snapshot.isShowingPredictions

            let shouldShowComposing = !snapshot.composingDisplay.isEmpty
            composingLabel.text = shouldShowComposing ? snapshot.composingDisplay : nil
            composingLabel.isHidden = !shouldShowComposing

            if shouldShowComposing != lastHasTopStrip {
                layoutCoreFrames()
            }
            applyCandidatesToPool()
            updateRightIcon()
            if scrollView.contentOffset.x != 0 {
                scrollView.setContentOffset(.zero, animated: false)
            }
            layoutPooledCandidateButtons()
        }
    }

    public func updateWithHandwritingCandidates(_ hwCandidates: [Candidate], statusHint: String) {
        UIView.performWithoutAnimation {
            candidates = hwCandidates
            isShowingPredictions = false
            let shouldShow = !statusHint.isEmpty
            composingLabel.text = shouldShow ? statusHint : nil
            composingLabel.isHidden = !shouldShow
            if shouldShow != lastHasTopStrip {
                layoutCoreFrames()
            }
            applyCandidatesToPool()
            updateRightIcon()
            if scrollView.contentOffset.x != 0 {
                scrollView.setContentOffset(.zero, animated: false)
            }
            layoutPooledCandidateButtons()
        }
    }

    private func applyCandidatesToPool() {
        let count = min(candidates.count, maxPooledButtons)
        let accentColor = KeyboardTheme.candidateAccent
        let customColor = KeyboardTheme.effectiveIsDark
            ? UIColor(red: 0.96, green: 0.82, blue: 0.45, alpha: 1.0)
            : UIColor(red: 0.72, green: 0.44, blue: 0.04, alpha: 1.0)
        let normalColor = isShowingPredictions ? KeyboardTheme.predictionTint : KeyboardTheme.primaryText

        for i in 0..<maxPooledButtons {
            let btn = pooledButtons[i]
            if i < count {
                let cand = candidates[i]
                btn.isHidden = false
                if btn.currentTitle != cand.displayText {
                    btn.setTitle(cand.displayText, for: .normal)
                }
                let isPrimaryFirst = (i == 0 && !isShowingPredictions)
                btn.titleLabel?.font = isPrimaryFirst ? cachedPrimaryFont : cachedRegularFont

                if isPrimaryFirst || cand.source == .punctuation {
                    btn.setTitleColor(accentColor, for: .normal)
                } else if cand.source == .customPhrase {
                    btn.setTitleColor(customColor, for: .normal)
                } else {
                    btn.setTitleColor(normalColor, for: .normal)
                }
            } else if !btn.isHidden {
                btn.isHidden = true
            }
        }
    }

    private func measuredWidth(for text: String) -> CGFloat {
        if let cached = widthCache[text] {
            return cached
        }
        let w = ceil((text as NSString).size(withAttributes: [.font: cachedPrimaryFont]).width)
        if widthCache.count > 500 {
            widthCache.removeAll(keepingCapacity: true)
        }
        widthCache[text] = w
        return w
    }

    private func layoutPooledCandidateButtons() {
        let h = scrollView.bounds.height
        guard h > 0 else { return }

        let count = min(candidates.count, maxPooledButtons)
        var x: CGFloat = 2
        let gap: CGFloat = 4

        for i in 0..<count {
            let btn = pooledButtons[i]
            let textW = measuredWidth(for: candidates[i].displayText)
            let btnW = max(textW + 20, 40)
            btn.frame = CGRect(x: x, y: 0, width: btnW, height: h)
            x += btnW + gap
        }
        scrollView.contentSize = CGSize(width: max(x + 8, scrollView.bounds.width), height: h)
    }

    private func updateRightIcon() {
        let mode: Int
        if isExpanded {
            mode = 2
        } else if candidates.count > 6 {
            mode = 1
        } else {
            mode = 0
        }
        guard mode != lastRightIconMode else { return }
        lastRightIconMode = mode
        UIView.performWithoutAnimation {
            let img = (mode == 2) ? Self.rightCollapseIcon : (mode == 1 ? Self.rightExpandIcon : Self.rightDismissIcon)
            rightButton.setImage(img, for: .normal)
        }
    }

    @objc private func handleIconTouchDown(_ sender: UIButton) {
        sender.alpha = 0.42
    }

    @objc private func handleIconTouchReset(_ sender: UIButton) {
        sender.alpha = 1.0
    }

    @objc private func handleCandidateTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < candidates.count else { return }
        KeyCapButton.hideGlobalCallout()
        onSelectCandidate?(candidates[idx])
    }

    @objc private func handleMenuTap() {
        menuButton.alpha = 1.0
        KeyCapButton.hideGlobalCallout()
        onToggleDrawer?()
    }

    @objc private func handleRightTap() {
        rightButton.alpha = 1.0
        KeyCapButton.hideGlobalCallout()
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

    private let scrollView = FastTouchScrollView()
    private let gridContainer = UIView()
    private var candidates: [Candidate] = []
    private var lastBuiltWidth: CGFloat = 0
    private var needsGridRebuild: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardTheme.panelOverlaySurface
        scrollView.alwaysBounceVertical = true
        addSubview(scrollView)
        scrollView.addSubview(gridContainer)
    }

    public func refreshThemeColors() {
        backgroundColor = KeyboardTheme.panelOverlaySurface
        needsGridRebuild = true
        if !isHidden { rebuildGridIfNeeded() }
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    public func setCandidates(_ list: [Candidate]) {
        candidates = list
        needsGridRebuild = true
        if !isHidden { rebuildGridIfNeeded() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        if abs(bounds.width - lastBuiltWidth) > 0.5 || needsGridRebuild {
            rebuildGridIfNeeded()
        }
    }

    private func rebuildGridIfNeeded() {
        let w = bounds.width
        guard w > 0 else { return }
        lastBuiltWidth = w
        needsGridRebuild = false

        gridContainer.subviews.forEach { $0.removeFromSuperview() }

        let fontSize = max(15.0, min(23.0, CustomConfigStore.shared.config.candidateFontSize))
        let font = UIFont.systemFont(ofSize: fontSize, weight: .regular)
        let padding: CGFloat = 8
        let gap: CGFloat = 6
        let rowHeight: CGFloat = max(38, fontSize + 18)
        var x = padding
        var y = padding

        for (index, cand) in candidates.enumerated() {
            let textW = ceil((cand.displayText as NSString).size(withAttributes: [.font: font]).width)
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
            btn.setTitleColor(KeyboardTheme.mutedText, for: .highlighted)
            btn.titleLabel?.font = font
            btn.backgroundColor = KeyboardTheme.keyNormalFill
            btn.layer.cornerRadius = 7.5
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
