import UIKit

/// Pure UIScrollView with ZERO UIControl subviews inside:
/// - Horizontal dragging starts on the very first pixel at native 120Hz (never fights UIButton!)
/// - Tapping any candidate highlights immediately on touch-down and commits on lift in 0ms!
private final class CandidateScrollView: UIScrollView {
    var onTouchDownPoint: ((CGPoint) -> Void)?
    var onTouchClear: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceHorizontal = true
        isDirectionalLockEnabled = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if let pt = touches.first?.location(in: self) {
            onTouchDownPoint?(pt)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        onTouchClear?()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        onTouchClear?()
    }
}

/// Ultra-responsive 120Hz candidate & prediction bar:
/// - Full-height scrollable strip (`y = 0..52pt`, zero dead zone on top composing label!)
/// - Pure UILabel pool (up to 36 candidates) + single UITapGestureRecognizer -> zero scroll/tap conflict!
/// - Generous 44×52pt left/right icon hit areas inset 4pt clear of iOS 27 curved Liquid Glass corners!
/// - Cached SF Symbol icons & measured word widths -> zero layout thrash per keystroke!
public final class CandidateBarView: UIView, UIScrollViewDelegate {

    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onToggleDrawer: (() -> Void)?
    public var onToggleExpandCandidates: (() -> Void)?
    public var onDismissKeyboard: (() -> Void)?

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
    private let scrollView = CandidateScrollView()
    private let touchHighlightPill = UIView()
    private let rightButton = UIButton(type: .custom)
    private let bottomSeparator = UIView()

    private let maxPooledLabels = 36
    private var pooledLabels: [UILabel] = []
    private var itemRanges: [(minX: CGFloat, maxX: CGFloat)] = []

    private var candidates: [Candidate] = []
    private var isExpanded: Bool = false
    private var isDrawerOpen: Bool = false
    private var isShowingPredictions: Bool = true
    private var isOverlayActive: Bool = false
    private var lastHasTopStrip: Bool = false
    private var lastRightIconMode: Int = -1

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
        backgroundColor = KeyboardTheme.touchCaptureClear

        // Scroll view spans FULL height between left & right icon buttons so swiping anywhere scrolls smoothly!
        scrollView.backgroundColor = KeyboardTheme.touchCaptureClear
        scrollView.delegate = self
        addSubview(scrollView)

        touchHighlightPill.layer.cornerRadius = 7
        touchHighlightPill.isHidden = true
        touchHighlightPill.isUserInteractionEnabled = false
        scrollView.addSubview(touchHighlightPill)

        for _ in 0..<maxPooledLabels {
            let lbl = UILabel()
            lbl.isHidden = true
            lbl.isUserInteractionEnabled = false
            lbl.textAlignment = .center
            lbl.lineBreakMode = .byClipping
            scrollView.addSubview(lbl)
            pooledLabels.append(lbl)
        }

        let tapGR = UITapGestureRecognizer(target: self, action: #selector(handleScrollTap(_:)))
        tapGR.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tapGR)

        scrollView.onTouchDownPoint = { [weak self] pt in
            self?.highlightItem(at: pt)
        }
        scrollView.onTouchClear = { [weak self] in
            self?.clearHighlightPill()
        }

        // Composing label floats transparently above candidate text without blocking scroll touches!
        composingLabel.font = .systemFont(ofSize: CustomConfigStore.shared.config.composingFontSize, weight: .regular)
        composingLabel.textColor = KeyboardTheme.secondaryHintText
        composingLabel.lineBreakMode = .byTruncatingHead
        composingLabel.isHidden = true
        composingLabel.isUserInteractionEnabled = false
        addSubview(composingLabel)

        menuButton.backgroundColor = KeyboardTheme.touchCaptureClear
        menuButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.85)
        menuButton.setImage(Self.menuClosedIcon, for: .normal)
        menuButton.adjustsImageWhenHighlighted = false
        menuButton.addTarget(self, action: #selector(handleIconTouchDown(_:)), for: .touchDown)
        menuButton.addTarget(self, action: #selector(handleIconTouchReset(_:)), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        menuButton.addTarget(self, action: #selector(handleMenuTap), for: .touchUpInside)
        addSubview(menuButton)

        rightButton.backgroundColor = KeyboardTheme.touchCaptureClear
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
            backgroundColor = KeyboardTheme.touchCaptureClear
            scrollView.backgroundColor = KeyboardTheme.touchCaptureClear
            menuButton.backgroundColor = KeyboardTheme.touchCaptureClear
            rightButton.backgroundColor = KeyboardTheme.touchCaptureClear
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
            rightButton.backgroundColor = KeyboardTheme.touchCaptureClear
        rightButton.tintColor = KeyboardTheme.primaryText.withAlphaComponent(0.78)
            bottomSeparator.backgroundColor = KeyboardTheme.separatorColor.withAlphaComponent(0.05)
            touchHighlightPill.backgroundColor = KeyboardTheme.effectiveIsDark
                ? UIColor(white: 1.0, alpha: 0.14)
                : UIColor(white: 0.0, alpha: 0.08)
            setDrawerOpen(isDrawerOpen, overlayActive: isOverlayActive)
            applyCandidatesToPool()
            layoutPooledCandidateLabels()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        layoutCoreFrames()
        layoutPooledCandidateLabels()
    }

    private func layoutCoreFrames() {
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        // Inset 4pt clear of iOS 27's rounded top glass bezel, generous 44pt width & full height!
        let sideInset: CGFloat = 4
        let iconW: CGFloat = 44
        let topPad: CGFloat = 4
        let hasTopStrip = !composingLabel.isHidden
        lastHasTopStrip = hasTopStrip

        menuButton.frame = CGRect(x: sideInset, y: topPad, width: iconW, height: max(28, h - topPad))
        rightButton.frame = CGRect(x: w - sideInset - iconW, y: topPad, width: iconW, height: max(28, h - topPad))

        let scrollX = sideInset + iconW
        let scrollW = max(0, w - (sideInset + iconW) * 2)
        // Full-height scrollView so swiping ANYWHERE vertically scrolls candidates effortlessly!
        scrollView.frame = CGRect(x: scrollX, y: 0, width: scrollW, height: h)

        if hasTopStrip {
            let compH = max(13, CustomConfigStore.shared.config.composingFontSize + 2)
            composingLabel.frame = CGRect(x: scrollX + 4, y: topPad, width: max(0, scrollW - 8), height: compH)
        }

        bottomSeparator.frame = CGRect(x: 16, y: h - 0.5, width: max(0, w - 32), height: 0.5)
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
                layoutPooledCandidateLabels()
            }
        }
    }

    public func update(with snapshot: EngineSnapshot, languageMode: InputLanguageMode) {
        UIView.performWithoutAnimation {
            candidates = snapshot.candidates
            isShowingPredictions = snapshot.isShowingPredictions
            clearHighlightPill()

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
            layoutPooledCandidateLabels()
        }
    }

    public func updateWithHandwritingCandidates(_ hwCandidates: [Candidate], statusHint: String) {
        UIView.performWithoutAnimation {
            candidates = hwCandidates
            isShowingPredictions = false
            clearHighlightPill()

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
            layoutPooledCandidateLabels()
        }
    }

    private func applyCandidatesToPool() {
        let count = min(candidates.count, maxPooledLabels)
        let accentColor = KeyboardTheme.candidateAccent
        let customColor = KeyboardTheme.effectiveIsDark
            ? UIColor(red: 0.96, green: 0.82, blue: 0.45, alpha: 1.0)
            : UIColor(red: 0.72, green: 0.44, blue: 0.04, alpha: 1.0)
        let normalColor = isShowingPredictions ? KeyboardTheme.predictionTint : KeyboardTheme.primaryText

        for i in 0..<maxPooledLabels {
            let lbl = pooledLabels[i]
            if i < count {
                let cand = candidates[i]
                lbl.isHidden = false
                if lbl.text != cand.displayText {
                    lbl.text = cand.displayText
                }
                let isPrimaryFirst = (i == 0 && !isShowingPredictions)
                lbl.font = isPrimaryFirst ? cachedPrimaryFont : cachedRegularFont

                if isPrimaryFirst || cand.source == .punctuation {
                    lbl.textColor = accentColor
                } else if cand.source == .customPhrase {
                    lbl.textColor = customColor
                } else {
                    lbl.textColor = normalColor
                }
            } else if !lbl.isHidden {
                lbl.isHidden = true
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

    private func layoutPooledCandidateLabels() {
        let h = scrollView.bounds.height
        guard h > 0 else { return }

        let count = min(candidates.count, maxPooledLabels)
        let hasTopStrip = !composingLabel.isHidden
        let labelY: CGFloat = hasTopStrip ? max(16, CustomConfigStore.shared.config.composingFontSize + 5) : 4
        let labelH = max(24, h - labelY - 1)

        itemRanges.removeAll(keepingCapacity: true)
        var x: CGFloat = 2
        let gap: CGFloat = 4

        for i in 0..<count {
            let lbl = pooledLabels[i]
            let textW = measuredWidth(for: candidates[i].displayText)
            let itemW = max(textW + 20, 40)
            lbl.frame = CGRect(x: x, y: labelY, width: itemW, height: labelH)
            itemRanges.append((x, x + itemW))
            x += itemW + gap
        }
        scrollView.contentSize = CGSize(width: max(x + 12, scrollView.bounds.width), height: h)
    }

    private func indexAtScrollX(_ x: CGFloat) -> Int? {
        for (idx, range) in itemRanges.enumerated() {
            if x >= range.minX - 2 && x <= range.maxX + 2 {
                return idx
            }
        }
        return nil
    }

    private func highlightItem(at pt: CGPoint) {
        guard let idx = indexAtScrollX(pt.x), idx < candidates.count else {
            clearHighlightPill()
            return
        }
        let f = pooledLabels[idx].frame
        touchHighlightPill.backgroundColor = KeyboardTheme.effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(white: 0.0, alpha: 0.08)
        touchHighlightPill.frame = f.insetBy(dx: 2, dy: 3)
        touchHighlightPill.isHidden = false
    }

    private func clearHighlightPill() {
        touchHighlightPill.isHidden = true
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        clearHighlightPill()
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

    @objc private func handleScrollTap(_ gr: UITapGestureRecognizer) {
        let pt = gr.location(in: scrollView)
        clearHighlightPill()
        guard let idx = indexAtScrollX(pt.x), idx < candidates.count else { return }
        KeyCapButton.hideGlobalCallout()
        onSelectCandidate?(candidates[idx])
    }

    @objc private func handleIconTouchDown(_ sender: UIButton) {
        sender.alpha = 0.42
    }

    @objc private func handleIconTouchReset(_ sender: UIButton) {
        sender.alpha = 1.0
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
/// Uses pure UILabel tiles + UITapGestureRecognizer inside UIScrollView for 120Hz smooth scrolling & 0ms tapping.
public final class ExpandedCandidatesOverlayView: UIView {
    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onClose: (() -> Void)?

    private let scrollView = UIScrollView()
    private let gridContainer = UIView()
    private var candidates: [Candidate] = []
    private var tileFrames: [CGRect] = []
    private var lastBuiltWidth: CGFloat = 0
    private var needsGridRebuild: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyboardTheme.panelOverlaySurface
        scrollView.alwaysBounceVertical = true
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        addSubview(scrollView)
        scrollView.addSubview(gridContainer)

        let tapGR = UITapGestureRecognizer(target: self, action: #selector(handleGridTap(_:)))
        scrollView.addGestureRecognizer(tapGR)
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
        tileFrames.removeAll(keepingCapacity: true)

        let fontSize = max(15.0, min(23.0, CustomConfigStore.shared.config.candidateFontSize))
        let font = UIFont.systemFont(ofSize: fontSize, weight: .regular)
        let padding: CGFloat = 8
        let gap: CGFloat = 6
        let rowHeight: CGFloat = max(38, fontSize + 18)
        var x = padding
        var y = padding

        for cand in candidates {
            let textW = ceil((cand.displayText as NSString).size(withAttributes: [.font: font]).width)
            let itemW = min(max(textW + 24, 48), w - padding * 2)
            if x + itemW > w - padding {
                x = padding
                y += rowHeight + gap
            }
            let rect = CGRect(x: x, y: y, width: itemW, height: rowHeight)
            let lbl = UILabel(frame: rect)
            lbl.text = cand.displayText
            lbl.textColor = KeyboardTheme.primaryText
            lbl.font = font
            lbl.textAlignment = .center
            lbl.backgroundColor = KeyboardTheme.keyNormalFill
            lbl.layer.cornerRadius = 7.5
            lbl.clipsToBounds = true
            lbl.isUserInteractionEnabled = false
            gridContainer.addSubview(lbl)
            tileFrames.append(rect)
            x += itemW + gap
        }

        let totalHeight = max(y + rowHeight + padding, bounds.height)
        gridContainer.frame = CGRect(x: 0, y: 0, width: w, height: totalHeight)
        scrollView.contentSize = CGSize(width: w, height: totalHeight)
    }

    @objc private func handleGridTap(_ gr: UITapGestureRecognizer) {
        let pt = gr.location(in: gridContainer)
        for (idx, rect) in tileFrames.enumerated() where rect.contains(pt) {
            guard idx < candidates.count else { return }
            onSelectCandidate?(candidates[idx])
            onClose?()
            return
        }
    }
}
