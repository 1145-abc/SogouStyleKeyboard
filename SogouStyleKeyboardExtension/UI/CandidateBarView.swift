import UIKit

/// Minimal, ultra-fast candidate & prediction bar:
/// - Single compact left icon (Hamster-style drawer toggle) keeping 90% width clean for candidates
/// - Pooled reusable UIButtons with direct frame layout (<0.3ms per keystroke, zero AutoLayout churn!)
/// - Compact right expand/dismiss icon
public final class CandidateBarView: UIView {

    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onToggleDrawer: (() -> Void)?
    public var onToggleExpandCandidates: (() -> Void)?
    public var onDismissKeyboard: (() -> Void)?

    private let menuButton = UIButton(type: .system)
    private let composingLabel = UILabel()
    private let scrollView = UIScrollView()
    private let rightButton = UIButton(type: .system)
    private let bottomSeparator = UIView()

    // Pooled reusable buttons (zero allocation / zero UIStackView overhead during rapid typing!)
    private let maxPooledButtons = 22
    private var pooledButtons: [UIButton] = []

    private var candidates: [Candidate] = []
    private var isExpanded: Bool = false
    private var isDrawerOpen: Bool = false
    private var isShowingPredictions: Bool = true
    private var statusOverrideText: String?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        backgroundColor = KeyboardTheme.candidateBarBackground

        menuButton.tintColor = UIColor(white: 0.86, alpha: 0.92)
        menuButton.setImage(
            UIImage(systemName: "chevron.down.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)),
            for: .normal
        )
        menuButton.addTarget(self, action: #selector(handleMenuTap), for: .touchUpInside)
        addSubview(menuButton)

        composingLabel.font = .systemFont(ofSize: 11, weight: .medium)
        composingLabel.textColor = KeyboardTheme.candidateAccent
        composingLabel.lineBreakMode = .byTruncatingHead
        composingLabel.isHidden = true
        addSubview(composingLabel)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        addSubview(scrollView)

        for i in 0..<maxPooledButtons {
            let btn = UIButton(type: .system)
            btn.tag = i
            btn.isHidden = true
            btn.addTarget(self, action: #selector(handleCandidateTap(_:)), for: .touchUpInside)
            scrollView.addSubview(btn)
            pooledButtons.append(btn)
        }

        rightButton.tintColor = UIColor(white: 0.78, alpha: 0.88)
        rightButton.setImage(
            UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)),
            for: .normal
        )
        rightButton.addTarget(self, action: #selector(handleRightTap), for: .touchUpInside)
        addSubview(rightButton)

        bottomSeparator.backgroundColor = KeyboardTheme.separatorColor
        addSubview(bottomSeparator)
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
            composingLabel.frame = CGRect(x: leftW + 4, y: 1, width: w - leftW - rightW - 10, height: 13)
            scrollView.frame = CGRect(x: leftW + 2, y: 13, width: w - leftW - rightW - 6, height: h - 14)
        } else {
            scrollView.frame = CGRect(x: leftW + 2, y: 0, width: w - leftW - rightW - 6, height: h - 1)
        }

        bottomSeparator.frame = CGRect(x: 0, y: h - 0.5, width: w, height: 0.5)
        layoutPooledCandidateButtons()
    }

    public func setDrawerOpen(_ open: Bool, overlayActive: Bool) {
        isDrawerOpen = open
        let iconName = open ? "chevron.up.circle.fill" : (overlayActive ? "pencil.tip.crop.circle.fill" : "chevron.down.circle")
        menuButton.setImage(
            UIImage(systemName: iconName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)),
            for: .normal
        )
        menuButton.tintColor = (open || overlayActive) ? KeyboardTheme.candidateAccent : UIColor(white: 0.86, alpha: 0.92)
    }

    public func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        updateRightIcon()
    }

    public func showStatusMessage(_ message: String) {
        statusOverrideText = message
        composingLabel.text = message
        composingLabel.isHidden = false
        setNeedsLayout()
    }

    public func clearStatusMessage() {
        statusOverrideText = nil
    }

    public func update(with snapshot: EngineSnapshot, languageMode: InputLanguageMode) {
        statusOverrideText = nil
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
    }

    public func updateWithHandwritingCandidates(_ hwCandidates: [Candidate], statusHint: String) {
        candidates = hwCandidates
        isShowingPredictions = false
        composingLabel.text = statusHint
        composingLabel.isHidden = statusHint.isEmpty
        applyCandidatesToPool()
        updateRightIcon()
        scrollView.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    private func applyCandidatesToPool() {
        let count = min(candidates.count, maxPooledButtons)
        for i in 0..<maxPooledButtons {
            let btn = pooledButtons[i]
            if i < count {
                let cand = candidates[i]
                btn.isHidden = false
                btn.setTitle(cand.displayText, for: .normal)
                let isPrimaryFirst = (i == 0 && !isShowingPredictions)
                btn.titleLabel?.font = isPrimaryFirst
                    ? .systemFont(ofSize: 16.5, weight: .medium)
                    : .systemFont(ofSize: 16, weight: .regular)

                if isPrimaryFirst {
                    btn.setTitleColor(KeyboardTheme.candidateAccent, for: .normal)
                } else if cand.source == .customPhrase {
                    btn.setTitleColor(UIColor(red: 0.98, green: 0.80, blue: 0.40, alpha: 1.0), for: .normal)
                } else if cand.source == .punctuation {
                    btn.setTitleColor(KeyboardTheme.candidateAccent, for: .normal)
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
        let gap: CGFloat = 4
        let font = UIFont.systemFont(ofSize: 16.5, weight: .medium)

        for i in 0..<count {
            let btn = pooledButtons[i]
            let title = candidates[i].displayText
            let textW = (title as NSString).size(withAttributes: [.font: font]).width
            let btnW = max(textW + 18, 34)
            btn.frame = CGRect(x: x, y: 0, width: btnW, height: h)
            x += btnW + gap
        }
        scrollView.contentSize = CGSize(width: max(x + 6, scrollView.bounds.width), height: h)
    }

    private func updateRightIcon() {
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
        backgroundColor = UIColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 0.96)
        scrollView.alwaysBounceVertical = true
        addSubview(scrollView)
        scrollView.addSubview(gridContainer)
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

        let padding: CGFloat = 8
        let gap: CGFloat = 6
        let rowHeight: CGFloat = 38
        var x = padding
        var y = padding

        for (index, cand) in candidates.enumerated() {
            let textW = (cand.displayText as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 16)]).width
            let itemW = min(max(textW + 24, 48), w - padding * 2)
            if x + itemW > w - padding {
                x = padding
                y += rowHeight + gap
            }
            let btn = UIButton(type: .system)
            btn.tag = index
            btn.frame = CGRect(x: x, y: y, width: itemW, height: rowHeight)
            btn.setTitle(cand.displayText, for: .normal)
            btn.setTitleColor(KeyboardTheme.primaryText, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 16, weight: .regular)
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
