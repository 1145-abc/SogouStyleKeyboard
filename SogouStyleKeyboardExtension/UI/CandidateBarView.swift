import UIKit

/// Top candidate & continuous prediction bar with composing pinyin preview,
/// quick Pinyin/Shuangpin switcher, Handwriting panel toggle, and Keyboard Overlay Handwriting toggle.
public final class CandidateBarView: UIView {

    public var onSelectCandidate: ((Candidate) -> Void)?
    public var onToggleExpandCandidates: (() -> Void)?
    public var onCycleScheme: (() -> Void)?
    public var onToggleHandwritingPanel: (() -> Void)?
    public var onToggleOverlayHandwriting: (() -> Void)?
    public var onDismissKeyboard: (() -> Void)?

    private let composingStripLabel = UILabel()
    private let schemeButton = UIButton(type: .system)
    private let handwritingButton = UIButton(type: .system)
    private let overlayButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let expandButton = UIButton(type: .system)
    private let bottomSeparator = UIView()

    private var candidates: [Candidate] = []
    private var isExpanded: Bool = false
    private var isHandwritingMode: Bool = false
    private var isOverlayEnabled: Bool = false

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

        composingStripLabel.font = .systemFont(ofSize: 11, weight: .medium)
        composingStripLabel.textColor = KeyboardTheme.candidateAccent
        composingStripLabel.lineBreakMode = .byTruncatingHead
        composingStripLabel.isHidden = true
        addSubview(composingStripLabel)

        styleChipButton(schemeButton)
        schemeButton.addTarget(self, action: #selector(handleSchemeTap), for: .touchUpInside)
        addSubview(schemeButton)

        styleChipButton(handwritingButton)
        handwritingButton.setTitle("手写", for: .normal)
        handwritingButton.addTarget(self, action: #selector(handleHandwritingTap), for: .touchUpInside)
        addSubview(handwritingButton)

        styleChipButton(overlayButton)
        overlayButton.setTitle("叠写", for: .normal)
        overlayButton.addTarget(self, action: #selector(handleOverlayTap), for: .touchUpInside)
        addSubview(overlayButton)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        addSubview(scrollView)

        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.spacing = 4
        stackView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 4),
            stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -6),
            stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stackView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        expandButton.setTitle("⌄", for: .normal)
        expandButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium)
        expandButton.setTitleColor(KeyboardTheme.secondaryHintText, for: .normal)
        expandButton.addTarget(self, action: #selector(handleExpandTap), for: .touchUpInside)
        addSubview(expandButton)

        bottomSeparator.backgroundColor = KeyboardTheme.separatorColor
        addSubview(bottomSeparator)

        refreshSchemeBadge()
    }

    private func styleChipButton(_ btn: UIButton) {
        btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        btn.setTitleColor(KeyboardTheme.secondaryHintText, for: .normal)
        btn.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
        btn.layer.cornerRadius = 6
        btn.contentEdgeInsets = UIEdgeInsets(top: 3, left: 5, bottom: 3, right: 5)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        let hasComposing = !composingStripLabel.isHidden
        let rightButtonW: CGFloat = 32

        if hasComposing {
            composingStripLabel.frame = CGRect(x: 10, y: 1, width: w - rightButtonW - 14, height: 13)
            schemeButton.isHidden = true
            handwritingButton.isHidden = true
            overlayButton.isHidden = true
            scrollView.frame = CGRect(x: 0, y: 13, width: w - rightButtonW, height: h - 14)
        } else {
            schemeButton.isHidden = false
            handwritingButton.isHidden = false
            overlayButton.isHidden = isHandwritingMode

            let chipY = (h - 24) / 2
            let chipGap: CGFloat = 4
            var curX: CGFloat = 6

            let schemeW: CGFloat = 40
            schemeButton.frame = CGRect(x: curX, y: chipY, width: schemeW, height: 24)
            curX += schemeW + chipGap

            let hwW: CGFloat = 36
            handwritingButton.frame = CGRect(x: curX, y: chipY, width: hwW, height: 24)
            curX += hwW + chipGap

            if !isHandwritingMode {
                let ovW: CGFloat = 36
                overlayButton.frame = CGRect(x: curX, y: chipY, width: ovW, height: 24)
                curX += ovW + chipGap
            }

            scrollView.frame = CGRect(x: curX, y: 0, width: max(0, w - curX - rightButtonW), height: h - 1)
        }

        expandButton.frame = CGRect(x: w - rightButtonW, y: 0, width: rightButtonW, height: h - 1)
        bottomSeparator.frame = CGRect(x: 0, y: h - 0.5, width: w, height: 0.5)
    }

    public func refreshSchemeBadge() {
        let title = KeyboardSettings.shared.pinyinScheme.shortName
        schemeButton.setTitle(title, for: .normal)
    }

    public func updateHandwritingBadges(isHandwritingPanel: Bool, isOverlayEnabled: Bool) {
        self.isHandwritingMode = isHandwritingPanel
        self.isOverlayEnabled = isOverlayEnabled

        handwritingButton.setTitle(isHandwritingPanel ? "26键" : "手写", for: .normal)
        handwritingButton.backgroundColor = isHandwritingPanel
            ? KeyboardTheme.keyAccentFill
            : UIColor(white: 1.0, alpha: 0.08)
        handwritingButton.setTitleColor(isHandwritingPanel ? .white : KeyboardTheme.secondaryHintText, for: .normal)

        overlayButton.backgroundColor = isOverlayEnabled
            ? KeyboardTheme.keyAccentFill
            : UIColor(white: 1.0, alpha: 0.08)
        overlayButton.setTitleColor(isOverlayEnabled ? .white : KeyboardTheme.secondaryHintText, for: .normal)
        setNeedsLayout()
    }

    public func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        expandButton.setTitle(expanded ? "⌃" : "⌄", for: .normal)
    }

    public func showStatusMessage(_ message: String) {
        composingStripLabel.text = message
        composingStripLabel.isHidden = false
        setNeedsLayout()
    }

    public func update(with snapshot: EngineSnapshot, languageMode: InputLanguageMode) {
        candidates = snapshot.candidates
        let composing = snapshot.composingDisplay

        if !composing.isEmpty {
            let modeTag = (languageMode == .english) ? "EN" : KeyboardSettings.shared.pinyinScheme.shortName
            composingStripLabel.text = "[\(modeTag)] \(composing)"
            composingStripLabel.isHidden = false
        } else {
            composingStripLabel.text = nil
            composingStripLabel.isHidden = true
        }

        rebuildCandidateButtons(isShowingPredictions: snapshot.isShowingPredictions)
        expandButton.setTitle(isExpanded ? "⌃" : (candidates.count > 6 ? "⌄" : "⌨"), for: .normal)
        scrollView.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    public func updateWithHandwritingCandidates(_ hwCandidates: [Candidate], statusHint: String) {
        candidates = hwCandidates
        composingStripLabel.text = statusHint
        composingStripLabel.isHidden = statusHint.isEmpty
        rebuildCandidateButtons(isShowingPredictions: false)
        expandButton.setTitle(isExpanded ? "⌃" : (candidates.count > 6 ? "⌄" : "⌨"), for: .normal)
        scrollView.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    private func rebuildCandidateButtons(isShowingPredictions: Bool) {
        for view in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for (index, candidate) in candidates.prefix(24).enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.setTitle(candidate.displayText, for: .normal)
            button.titleLabel?.font = (index == 0 && !isShowingPredictions)
                ? .systemFont(ofSize: 16.5, weight: .semibold)
                : .systemFont(ofSize: 16, weight: .regular)

            if index == 0 && !isShowingPredictions {
                button.setTitleColor(KeyboardTheme.candidateAccent, for: .normal)
                button.backgroundColor = UIColor(red: 0.20, green: 0.52, blue: 0.95, alpha: 0.16)
                button.layer.cornerRadius = 6
            } else if candidate.source == .customPhrase {
                button.setTitleColor(UIColor(red: 0.98, green: 0.82, blue: 0.42, alpha: 1.0), for: .normal)
                button.backgroundColor = UIColor(red: 0.98, green: 0.82, blue: 0.42, alpha: 0.12)
                button.layer.cornerRadius = 6
            } else if candidate.source == .punctuation {
                button.setTitleColor(KeyboardTheme.candidateAccent, for: .normal)
                button.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
                button.layer.cornerRadius = 6
            } else {
                button.setTitleColor(isShowingPredictions ? KeyboardTheme.predictionTint : KeyboardTheme.primaryText, for: .normal)
                button.backgroundColor = .clear
            }

            button.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
            button.addTarget(self, action: #selector(handleCandidateTap(_:)), for: .touchUpInside)
            stackView.addArrangedSubview(button)
        }
    }

    @objc private func handleCandidateTap(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < candidates.count else { return }
        onSelectCandidate?(candidates[idx])
    }

    @objc private func handleExpandTap() {
        if candidates.count > 6 || isExpanded {
            onToggleExpandCandidates?()
        } else {
            onDismissKeyboard?()
        }
    }

    @objc private func handleSchemeTap() {
        onCycleScheme?()
    }

    @objc private func handleHandwritingTap() {
        onToggleHandwritingPanel?()
    }

    @objc private func handleOverlayTap() {
        onToggleOverlayHandwriting?()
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
        backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.96)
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
