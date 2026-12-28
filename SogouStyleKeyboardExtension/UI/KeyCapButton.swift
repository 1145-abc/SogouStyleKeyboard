import UIKit

public enum KeyCapStyle {
    case regular
    case function
    case accent
    case borderless
}

public enum KeyCapBehavior {
    case standard
    case backspace
    case spaceTrackpad
    case shift
}

/// Feather-light 120Hz custom key control:
/// - Zero-lag tap & instant 13pt swipe-up / swipe-down
/// - Authentic iOS/Sogou long-press floating popup card with slide-to-select multiple symbols
/// - Backspace left-swipe fast delete (with right-swipe restore) + long-press repeat delete
/// - Spacebar long-press drag cursor trackpad
public final class KeyCapButton: UIControl {

    private enum ActiveGesture {
        case primary
        case swipeUp
        case swipeDown
        case longPressCard
    }

    public var keyStyle: KeyCapStyle = .regular {
        didSet { updateAppearance() }
    }

    public var behavior: KeyCapBehavior = .standard
    public var showsPopup: Bool = true
    public var secondaryOutput: String?
    public var swipeDownOutput: String?
    public var longPressOutput: String?
    /// Options displayed in the floating card when long-pressing this key (slide finger to select!).
    public var longPressCardOptions: [String] = []

    public var primaryTitle: String = "" {
        didSet {
            if primaryAttributedTitle == nil {
                primaryLabel.text = primaryTitle
            }
            updateLayoutForHints()
        }
    }

    public var primaryAttributedTitle: NSAttributedString? {
        didSet {
            if let attr = primaryAttributedTitle {
                primaryLabel.attributedText = attr
            } else {
                primaryLabel.text = primaryTitle
            }
        }
    }

    public var symbolIconName: String? {
        didSet {
            if let name = symbolIconName {
                let config = UIImage.SymbolConfiguration(pointSize: symbolIconPointSize, weight: .regular)
                iconView.image = UIImage(systemName: name, withConfiguration: config)
                iconView.isHidden = false
                primaryLabel.isHidden = true
            } else {
                iconView.image = nil
                iconView.isHidden = true
                primaryLabel.isHidden = false
            }
        }
    }

    public var symbolIconPointSize: CGFloat = 18.0 {
        didSet {
            if let name = symbolIconName {
                let config = UIImage.SymbolConfiguration(pointSize: symbolIconPointSize, weight: .regular)
                iconView.image = UIImage(systemName: name, withConfiguration: config)
            }
        }
    }

    public var topHintTitle: String? {
        didSet {
            hintLabel.text = topHintTitle
            hintLabel.isHidden = (topHintTitle == nil || topHintTitle?.isEmpty == true)
            updateLayoutForHints()
        }
    }

    public var bottomHintTitle: String? {
        didSet {
            bottomHintLabel.text = bottomHintTitle
            bottomHintLabel.isHidden = (bottomHintTitle == nil || bottomHintTitle?.isEmpty == true)
            updateLayoutForHints()
        }
    }

    public var primaryFont: UIFont = .systemFont(ofSize: 21, weight: .regular) {
        didSet { primaryLabel.font = primaryFont }
    }

    public var isToggledOn: Bool = false {
        didSet { updateAppearance() }
    }

    // Callbacks
    public var onTap: (() -> Void)?
    public var onSecondary: (() -> Void)?
    public var onSwipeDown: (() -> Void)?
    public var onLongPress: (() -> Void)?
    public var onLongPressSelectOption: ((String) -> Void)?
    public var onDoubleTap: (() -> Void)?
    public var onSwipeLeft: (() -> Void)?
    public var onBackspaceSwipeStart: (() -> Void)?
    public var onBackspaceSwipeDelta: ((Int) -> Void)?
    public var onBackspaceSwipeEnd: ((Int) -> Void)?
    public var onRepeatTick: (() -> Void)?
    public var onTrackpadStart: (() -> Void)?
    public var onTrackpadMove: ((Int) -> Void)?
    public var onTrackpadEnd: (() -> Void)?

    private let primaryLabel = UILabel()
    private let iconView = UIImageView()
    private let hintLabel = UILabel()
    private let bottomHintLabel = UILabel()

    // Floating long-press selection card
    private var cardView: UIView?
    private var cardItemLabels: [UILabel] = []
    private var cardOptionsActive: [String] = []
    private var selectedCardIndex: Int = 0

    private var touchStartPoint: CGPoint = .zero
    private var activeGesture: ActiveGesture = .primary
    private var isSwipeLeftClearActive: Bool = false
    private var backspaceSwipeLastX: CGFloat = 0
    private var backspaceSwipeAccumX: CGFloat = 0
    private var backspaceSwipeTotalSteps: Int = 0
    private var isTrackpadActive: Bool = false
    private var trackpadAccumulatedX: CGFloat = 0
    private var lastTrackpadX: CGFloat = 0
    private var repeatTickCount: Int = 0
    private var lastTapTimestamp: TimeInterval = 0

    private var longPressTimer: Timer?
    private var repeatTimer: Timer?
    private static let hapticLight: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        return g
    }()
    private static let hapticSelection: UISelectionFeedbackGenerator = {
        let g = UISelectionFeedbackGenerator()
        g.prepare()
        return g
    }()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    deinit {
        cancelTimers()
        dismissCard()
    }

    public func refreshThemeColors() {
        updateAppearance()
    }

    public func triggerProgrammaticTap() {
        triggerLightHaptic()
        onTap?()
    }

    private func setupView() {
        isExclusiveTouch = false
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        layer.borderWidth = 0
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 0.3

        hintLabel.font = .systemFont(ofSize: 9.5, weight: .regular)
        hintLabel.textColor = KeyboardTheme.secondaryHintText
        hintLabel.textAlignment = .center
        hintLabel.isUserInteractionEnabled = false
        hintLabel.isHidden = true
        addSubview(hintLabel)

        bottomHintLabel.font = .systemFont(ofSize: 8.5, weight: .regular)
        bottomHintLabel.textColor = KeyboardTheme.mutedText
        bottomHintLabel.textAlignment = .center
        bottomHintLabel.isUserInteractionEnabled = false
        bottomHintLabel.isHidden = true
        addSubview(bottomHintLabel)

        primaryLabel.font = primaryFont
        primaryLabel.textColor = KeyboardTheme.primaryText
        primaryLabel.textAlignment = .center
        primaryLabel.adjustsFontSizeToFitWidth = true
        primaryLabel.minimumScaleFactor = 0.65
        primaryLabel.isUserInteractionEnabled = false
        addSubview(primaryLabel)

        iconView.contentMode = .center
        iconView.tintColor = KeyboardTheme.primaryText
        iconView.isUserInteractionEnabled = false
        iconView.isHidden = true
        addSubview(iconView)

        updateAppearance()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if keyStyle == .borderless {
            layer.shadowOpacity = 0
            layer.shadowPath = nil
        } else {
            layer.shadowOpacity = 0.22
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
        }
        iconView.frame = bounds
        updateLayoutForHints()
    }

    private func updateLayoutForHints() {
        let w = bounds.width
        let h = bounds.height
        guard w > 0 && h > 0 else { return }

        let showTop = !hintLabel.isHidden
        let showBottom = !bottomHintLabel.isHidden

        if !showTop && !showBottom {
            primaryLabel.frame = CGRect(x: 2, y: 0, width: w - 4, height: h)
        } else if showTop && !showBottom {
            let hintH: CGFloat = min(13, h * 0.29)
            hintLabel.frame = CGRect(x: 1, y: 2.5, width: w - 2, height: hintH)
            primaryLabel.frame = CGRect(x: 1, y: hintH - 1.5, width: w - 2, height: h - hintH + 0.5)
        } else if !showTop && showBottom {
            let botH: CGFloat = min(11, h * 0.24)
            primaryLabel.frame = CGRect(x: 1, y: 1, width: w - 2, height: h - botH - 1)
            bottomHintLabel.frame = CGRect(x: 1, y: h - botH - 1.5, width: w - 2, height: botH)
        } else {
            let topH: CGFloat = min(12, h * 0.26)
            let botH: CGFloat = min(10.5, h * 0.22)
            hintLabel.frame = CGRect(x: 1, y: 2, width: w - 2, height: topH)
            primaryLabel.frame = CGRect(x: 1, y: topH - 1, width: w - 2, height: h - topH - botH + 1)
            bottomHintLabel.frame = CGRect(x: 1, y: h - botH - 1.5, width: w - 2, height: botH)
        }
    }

    private func updateAppearance() {
        if isSwipeLeftClearActive {
            backgroundColor = KeyboardTheme.keyDangerHighlight
            primaryLabel.textColor = .white
            iconView.tintColor = .white
            return
        }
        if isTrackpadActive {
            backgroundColor = KeyboardTheme.keyTrackpadFill
            primaryLabel.textColor = .white
            iconView.tintColor = .white
            return
        }

        let fill: UIColor
        switch keyStyle {
        case .regular:
            fill = isHighlighted ? KeyboardTheme.keyNormalHighlight : KeyboardTheme.keyNormalFill
        case .function:
            if isToggledOn {
                fill = UIColor(white: 1.0, alpha: 0.34)
            } else {
                fill = isHighlighted ? KeyboardTheme.keyFunctionHighlight : KeyboardTheme.keyFunctionFill
            }
        case .accent:
            fill = isHighlighted ? KeyboardTheme.keyAccentHighlight : KeyboardTheme.keyAccentFill
        case .borderless:
            fill = isHighlighted ? UIColor(white: 1.0, alpha: 0.14) : .clear
        }

        backgroundColor = fill
        hintLabel.textColor = (activeGesture == .swipeUp || activeGesture == .longPressCard)
            ? KeyboardTheme.secondaryHintActive
            : KeyboardTheme.secondaryHintText
        bottomHintLabel.textColor = (activeGesture == .swipeDown)
            ? KeyboardTheme.secondaryHintActive
            : KeyboardTheme.mutedText
        if primaryAttributedTitle == nil {
            primaryLabel.textColor = (activeGesture != .primary) ? KeyboardTheme.mutedText : KeyboardTheme.primaryText
        }
        iconView.tintColor = KeyboardTheme.primaryText
    }

    // MARK: - Touch Handling

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard let touch = touches.first else { return }

        cancelTimers()
        dismissCard()
        touchStartPoint = touch.location(in: self)
        activeGesture = .primary
        isSwipeLeftClearActive = false
        backspaceSwipeLastX = touchStartPoint.x
        backspaceSwipeAccumX = 0
        backspaceSwipeTotalSteps = 0
        isTrackpadActive = false
        trackpadAccumulatedX = 0
        lastTrackpadX = touchStartPoint.x
        repeatTickCount = 0

        isHighlighted = true
        updateAppearance()
        triggerLightHaptic()

        let cfg = CustomConfigStore.shared.config

        switch behavior {
        case .standard:
            let hasLongPress = !longPressCardOptions.isEmpty || (onLongPress != nil) || (secondaryOutput != nil && onSecondary != nil)
            if hasLongPress {
                let dur = max(0.18, min(0.55, cfg.longPressDuration))
                longPressTimer = Timer.scheduledTimer(withTimeInterval: dur, repeats: false) { [weak self] _ in
                    self?.presentLongPressCard()
                }
            }

        case .backspace:
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.30, repeats: false) { [weak self] _ in
                self?.startBackspaceRepeat()
            }

        case .spaceTrackpad:
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self] _ in
                self?.enterTrackpadMode()
            }

        case .shift:
            break
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        guard let touch = touches.first else { return }

        // If the floating long-press card is open, track horizontal finger position to highlight options!
        if activeGesture == .longPressCard, let card = cardView, !cardItemLabels.isEmpty {
            let ptInCard = touch.location(in: card)
            let itemW = card.bounds.width / CGFloat(cardItemLabels.count)
            let rawIdx = Int(floor(ptInCard.x / itemW))
            let clamped = max(0, min(cardItemLabels.count - 1, rawIdx))
            if clamped != selectedCardIndex {
                selectedCardIndex = clamped
                updateCardSelectionHighlight()
                triggerSelectionHaptic()
            }
            return
        }

        let loc = touch.location(in: self)
        let dx = loc.x - touchStartPoint.x
        let dy = loc.y - touchStartPoint.y
        let cfg = CustomConfigStore.shared.config
        let threshold = max(10.0, min(28.0, cfg.swipeThreshold))

        switch behavior {
        case .standard:
            if dy <= -threshold && secondaryOutput != nil && onSecondary != nil {
                if activeGesture != .swipeUp {
                    longPressTimer?.invalidate()
                    longPressTimer = nil
                    activeGesture = .swipeUp
                    updateAppearance()
                    triggerSelectionHaptic()
                }
            } else if dy >= threshold && cfg.enableSwipeDown && swipeDownOutput != nil && onSwipeDown != nil {
                if activeGesture != .swipeDown {
                    longPressTimer?.invalidate()
                    longPressTimer = nil
                    activeGesture = .swipeDown
                    updateAppearance()
                    triggerSelectionHaptic()
                }
            } else if abs(dy) < threshold * 0.45 && (activeGesture == .swipeUp || activeGesture == .swipeDown) {
                activeGesture = .primary
                updateAppearance()
            }

        case .backspace:
            if repeatTimer == nil {
                if !isSwipeLeftClearActive && dx <= -16 {
                    longPressTimer?.invalidate()
                    longPressTimer = nil
                    isSwipeLeftClearActive = true
                    backspaceSwipeLastX = loc.x
                    backspaceSwipeAccumX = 0
                    backspaceSwipeTotalSteps = 0
                    updateAppearance()
                    triggerSelectionHaptic()
                    onBackspaceSwipeStart?()
                }
                if isSwipeLeftClearActive {
                    let deltaX = backspaceSwipeLastX - loc.x
                    backspaceSwipeLastX = loc.x
                    backspaceSwipeAccumX += deltaX
                    let stepDist: CGFloat = 10.5
                    let steps = Int(backspaceSwipeAccumX / stepDist)
                    if steps != 0 {
                        backspaceSwipeAccumX -= CGFloat(steps) * stepDist
                        backspaceSwipeTotalSteps += steps
                        onBackspaceSwipeDelta?(steps)
                        triggerSelectionHaptic()
                    }
                }
            }

        case .spaceTrackpad:
            if !isTrackpadActive && abs(dx) >= 16 {
                enterTrackpadMode()
            }
            if isTrackpadActive {
                let delta = loc.x - lastTrackpadX
                lastTrackpadX = loc.x
                trackpadAccumulatedX += delta
                let stepThreshold: CGFloat = 10.0
                let steps = Int(trackpadAccumulatedX / stepThreshold)
                if steps != 0 {
                    trackpadAccumulatedX -= CGFloat(steps) * stepThreshold
                    onTrackpadMove?(steps)
                    triggerSelectionHaptic()
                }
            }

        case .shift:
            break
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        let hadRepeat = (repeatTimer != nil)
        let wasSwipeClear = isSwipeLeftClearActive
        let wasTrackpad = isTrackpadActive
        let finalGesture = activeGesture
        let chosenOption: String? = (finalGesture == .longPressCard && selectedCardIndex < cardOptionsActive.count)
            ? cardOptionsActive[selectedCardIndex]
            : nil

        cancelTimers()
        dismissCard()

        isHighlighted = false
        activeGesture = .primary
        isSwipeLeftClearActive = false
        isTrackpadActive = false
        if primaryAttributedTitle == nil && symbolIconName == nil {
            primaryLabel.text = primaryTitle
        }
        updateAppearance()

        switch behavior {
        case .standard:
            switch finalGesture {
            case .swipeUp:
                onSecondary?()
            case .swipeDown:
                onSwipeDown?()
            case .longPressCard:
                if let opt = chosenOption, let handler = onLongPressSelectOption {
                    handler(opt)
                } else if let lp = onLongPress {
                    lp()
                } else {
                    onSecondary?()
                }
            case .primary:
                onTap?()
            }

        case .backspace:
            if wasSwipeClear {
                if let swipeEnd = onBackspaceSwipeEnd {
                    swipeEnd(backspaceSwipeTotalSteps)
                } else {
                    onSwipeLeft?()
                }
            } else if !hadRepeat {
                onTap?()
            }

        case .spaceTrackpad:
            if wasTrackpad {
                onTrackpadEnd?()
            } else {
                onTap?()
            }

        case .shift:
            let now = Date().timeIntervalSince1970
            if now - lastTapTimestamp < 0.28, let doubleTap = onDoubleTap {
                lastTapTimestamp = 0
                doubleTap()
            } else {
                lastTapTimestamp = now
                onTap?()
            }
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        let wasTrackpad = isTrackpadActive
        cancelTimers()
        dismissCard()
        isHighlighted = false
        activeGesture = .primary
        isSwipeLeftClearActive = false
        backspaceSwipeAccumX = 0
        backspaceSwipeTotalSteps = 0
        isTrackpadActive = false
        if primaryAttributedTitle == nil && symbolIconName == nil {
            primaryLabel.text = primaryTitle
        }
        updateAppearance()
        if wasTrackpad {
            onTrackpadEnd?()
        }
    }

    // MARK: - Long-Press Floating Card (长按弹出卡片选择)

    private func presentLongPressCard() {
        guard activeGesture == .primary else { return }
        activeGesture = .longPressCard
        updateAppearance()
        triggerSelectionHaptic()

        var options = longPressCardOptions
        if options.isEmpty, let fallback = longPressOutput ?? secondaryOutput, !fallback.isEmpty {
            options = [fallback]
        }
        guard !options.isEmpty, let host = findPopupHostView() else { return }

        cardOptionsActive = options
        selectedCardIndex = 0

        let itemW: CGFloat = options.count == 1 ? 46 : 40
        let cardW = max(46, itemW * CGFloat(options.count) + 12)
        let cardH: CGFloat = 46
        let keyRectInHost = convert(bounds, to: host)
        let desiredX = keyRectInHost.midX - cardW * 0.5
        let clampedX = max(6, min(host.bounds.width - cardW - 6, desiredX))
        let clampedY = max(4, keyRectInHost.minY - cardH - 8)

        let card = UIView(frame: CGRect(x: clampedX, y: clampedY, width: cardW, height: cardH))
        card.backgroundColor = KeyboardTheme.popupCardFill
        card.layer.cornerRadius = 11
        card.layer.borderWidth = 0.6
        card.layer.borderColor = UIColor(white: 1.0, alpha: 0.16).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.42
        card.layer.shadowOffset = CGSize(width: 0, height: 3)
        card.layer.shadowRadius = 6
        card.layer.shadowPath = UIBezierPath(roundedRect: card.bounds, cornerRadius: 11).cgPath
        card.isUserInteractionEnabled = false

        var labels: [UILabel] = []
        let innerPad: CGFloat = 6
        let slotW = (cardW - innerPad * 2) / CGFloat(options.count)
        for (idx, opt) in options.enumerated() {
            let lbl = UILabel(frame: CGRect(
                x: innerPad + CGFloat(idx) * slotW,
                y: 5,
                width: slotW,
                height: cardH - 10
            ))
            lbl.text = opt
            lbl.textAlignment = .center
            lbl.font = .systemFont(ofSize: opt.count > 1 ? 15 : 21, weight: .medium)
            lbl.layer.cornerRadius = 7
            lbl.clipsToBounds = true
            card.addSubview(lbl)
            labels.append(lbl)
        }

        host.addSubview(card)
        cardView = card
        cardItemLabels = labels
        updateCardSelectionHighlight()
    }

    private func updateCardSelectionHighlight() {
        for (idx, lbl) in cardItemLabels.enumerated() {
            if idx == selectedCardIndex {
                lbl.backgroundColor = KeyboardTheme.popupCardHighlightFill
                lbl.textColor = .white
            } else {
                lbl.backgroundColor = .clear
                lbl.textColor = UIColor(white: 0.84, alpha: 0.92)
            }
        }
    }

    private func dismissCard() {
        cardView?.removeFromSuperview()
        cardView = nil
        cardItemLabels.removeAll()
        cardOptionsActive.removeAll()
        selectedCardIndex = 0
    }

    // MARK: - Other Helpers

    private func startBackspaceRepeat() {
        guard !isSwipeLeftClearActive else { return }
        onRepeatTick?()
        repeatTickCount = 1
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.072, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            self.repeatTickCount += 1
            self.onRepeatTick?()
            if self.repeatTickCount == 10 {
                timer.invalidate()
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.044, repeats: true) { [weak self] inner in
                    guard let self = self else {
                        inner.invalidate()
                        return
                    }
                    self.onRepeatTick?()
                }
            }
        }
    }

    private func enterTrackpadMode() {
        guard !isTrackpadActive else { return }
        longPressTimer?.invalidate()
        longPressTimer = nil
        isTrackpadActive = true
        updateAppearance()
        triggerSelectionHaptic()
        onTrackpadStart?()
    }

    private func cancelTimers() {
        longPressTimer?.invalidate()
        longPressTimer = nil
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    private func findPopupHostView() -> UIView? {
        var current = superview
        while let parent = current?.superview {
            current = parent
        }
        return current
    }

    private func triggerLightHaptic() {
        guard KeyboardSettings.shared.hapticFeedbackEnabled else { return }
        Self.hapticLight.impactOccurred(intensity: 0.36)
    }

    private func triggerSelectionHaptic() {
        guard KeyboardSettings.shared.hapticFeedbackEnabled else { return }
        Self.hapticSelection.selectionChanged()
    }
}
