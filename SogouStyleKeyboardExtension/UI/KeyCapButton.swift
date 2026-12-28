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

/// Pre-allocated, single-instance iOS/Sogou tear-drop neck-connected key preview bubble (matching Screenshot 1).
/// Uses a single CAShapeLayer with zero view allocation per keystroke for 120Hz feather-light speed.
private final class ReusableKeyCalloutView: UIView {
    static let shared = ReusableKeyCalloutView()

    private let shapeLayer = CAShapeLayer()
    private let textLabel = UILabel()

    private init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(shapeLayer)

        textLabel.textAlignment = .center
        textLabel.font = .systemFont(ofSize: 32, weight: .regular)
        textLabel.textColor = .white
        textLabel.adjustsFontSizeToFitWidth = true
        textLabel.minimumScaleFactor = 0.6
        addSubview(textLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(above keyRect: CGRect, in hostView: UIView, text: String, accented: Bool) {
        let baseW = keyRect.width
        let baseH = keyRect.height
        let headW = max(baseW * 1.48, 52)
        // Dynamically fit inside hostView top edge so Row 1 (Q–P) callout is NEVER clipped at the top!
        let availAbove = max(44.0, keyRect.minY - 2.0)
        let headH: CGFloat = min(50.0, max(38.0, availAbove - 8.0))
        let neckH: CGFloat = min(12.0, max(6.0, availAbove - headH))
        let totalH = headH + neckH + baseH

        // Clamp head horizontally inside host bounds (matching native iOS left/right edge key callout)
        let desiredHeadMinX = keyRect.midX - headW * 0.5
        let clampedHeadMinX = max(3, min(hostView.bounds.width - headW - 3, desiredHeadMinX))
        let minX = min(clampedHeadMinX, keyRect.minX)
        let maxX = max(clampedHeadMinX + headW, keyRect.maxX)
        let totalW = maxX - minX

        let topY = max(2.0, keyRect.minY - headH - neckH)
        frame = CGRect(x: minX, y: topY, width: totalW, height: totalH)

        // Local coordinates inside callout view
        let hLeft = clampedHeadMinX - minX
        let hRight = hLeft + headW
        let bLeft = keyRect.minX - minX
        let bRight = bLeft + baseW
        let rHead: CGFloat = 10
        let rBase: CGFloat = KeyboardTheme.keyCornerRadius
        let headBottomY = headH
        let baseTopY = headH + neckH

        let path = UIBezierPath()
        // Top-left of head -> top-right of head
        path.move(to: CGPoint(x: hLeft + rHead, y: 0))
        path.addLine(to: CGPoint(x: hRight - rHead, y: 0))
        path.addQuadCurve(to: CGPoint(x: hRight, y: rHead), controlPoint: CGPoint(x: hRight, y: 0))
        path.addLine(to: CGPoint(x: hRight, y: headBottomY - rHead))
        // Right smooth neck curve down to key base
        path.addCurve(
            to: CGPoint(x: bRight, y: baseTopY + 4),
            controlPoint1: CGPoint(x: hRight, y: headBottomY + 4),
            controlPoint2: CGPoint(x: bRight, y: baseTopY - 6)
        )
        path.addLine(to: CGPoint(x: bRight, y: totalH - rBase))
        path.addQuadCurve(to: CGPoint(x: bRight - rBase, y: totalH), controlPoint: CGPoint(x: bRight, y: totalH))
        path.addLine(to: CGPoint(x: bLeft + rBase, y: totalH))
        path.addQuadCurve(to: CGPoint(x: bLeft, y: totalH - rBase), controlPoint: CGPoint(x: bLeft, y: totalH))
        path.addLine(to: CGPoint(x: bLeft, y: baseTopY + 4))
        // Left smooth neck curve up to head
        path.addCurve(
            to: CGPoint(x: hLeft, y: headBottomY - rHead),
            controlPoint1: CGPoint(x: bLeft, y: baseTopY - 6),
            controlPoint2: CGPoint(x: hLeft, y: headBottomY + 4)
        )
        path.addLine(to: CGPoint(x: hLeft, y: rHead))
        path.addQuadCurve(to: CGPoint(x: hLeft + rHead, y: 0), controlPoint: CGPoint(x: hLeft, y: 0))
        path.close()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shapeLayer.path = path.cgPath
        shapeLayer.fillColor = KeyboardTheme.calloutFill.cgColor
        shapeLayer.strokeColor = KeyboardTheme.calloutBorder.cgColor
        shapeLayer.lineWidth = 0.6
        CATransaction.commit()

        textLabel.frame = CGRect(x: hLeft + 4, y: 2, width: headW - 8, height: headH - 2)
        textLabel.text = text
        textLabel.font = .systemFont(ofSize: text.count > 1 ? 20 : 32, weight: .regular)
        textLabel.textColor = accented ? KeyboardTheme.secondaryHintActive : KeyboardTheme.calloutText

        if superview !== hostView {
            hostView.addSubview(self)
        } else {
            hostView.bringSubviewToFront(self)
        }
        isHidden = false
    }

    func hide() {
        isHidden = true
    }
}

public enum KeyVisualGesture {
    case primary
    case swipeUp
    case swipeDown
    case longPressCard
}

/// Feather-light 120Hz custom key view (pure UIView — zero UIControl single-touch tracking conflict,
/// zero per-key GPU shadow passes over iOS Liquid Glass!).
/// Can be driven either by QwertyKeyboardView's unified multi-touch tracker OR standalone (Numpad/Symbol/Handwriting).
public final class KeyCapButton: UIView {

    private typealias ActiveGesture = KeyVisualGesture

    /// Tracks currently held primary letter key in standalone mode.
    private static weak var activePrimaryKey: KeyCapButton?

    public var isLetterKey: Bool = false
    private var isKeyHighlighted: Bool = false

    public var keyStyle: KeyCapStyle = .regular {
        didSet { updateAppearance() }
    }

    public var behavior: KeyCapBehavior = .standard
    public var showsPopup: Bool = true
    public var secondaryOutput: String?
    public var swipeDownOutput: String?
    public var longPressOutput: String?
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

    private var cardView: UIView?
    private var cardItemLabels: [UILabel] = []
    private var cardOptionsActive: [String] = []
    private var selectedCardIndex: Int = 0

    private var touchStartPoint: CGPoint = .zero
    private var activeGesture: ActiveGesture = .primary
    private var didFlushByRollover: Bool = false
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
    private static var hapticLight: UIImpactFeedbackGenerator?
    private static var hapticSelection: UISelectionFeedbackGenerator?

    public static func hideGlobalCallout() {
        ReusableKeyCalloutView.shared.hide()
    }

    public static func triggerGlobalLightHaptic() {
        guard KeyboardSettings.shared.hapticFeedbackEnabled else { return }
        if hapticLight == nil {
            let g = UIImpactFeedbackGenerator(style: .light)
            g.prepare()
            hapticLight = g
        }
        hapticLight?.impactOccurred(intensity: 0.32)
    }

    public static func triggerGlobalSelectionHaptic() {
        guard KeyboardSettings.shared.hapticFeedbackEnabled else { return }
        if hapticSelection == nil {
            let g = UISelectionFeedbackGenerator()
            g.prepare()
            hapticSelection = g
        }
        hapticSelection?.selectionChanged()
    }

    /// External visual driver for QwertyKeyboardView's unified multi-touch engine.
    public func setExternalVisualState(
        pressed: Bool,
        gesture: KeyVisualGesture = .primary,
        swipeClear: Bool = false,
        trackpad: Bool = false
    ) {
        isKeyHighlighted = pressed
        activeGesture = gesture
        isSwipeLeftClearActive = swipeClear
        isTrackpadActive = trackpad
        updateAppearance()
    }

    public func showExternalCallout(text: String, accented: Bool) {
        showCallout(text: text, accented: accented)
    }

    public func presentExternalLongPressCard() -> Bool {
        var options = longPressCardOptions
        if options.isEmpty, let fallback = longPressOutput ?? secondaryOutput, !fallback.isEmpty {
            options = [fallback]
        }
        guard !options.isEmpty else { return false }
        ReusableKeyCalloutView.shared.hide()
        activeGesture = .longPressCard
        updateAppearance()
        Self.triggerGlobalSelectionHaptic()
        buildCardOverlay(options: options)
        return true
    }

    public func updateExternalCardSelection(in sourceView: UIView, point: CGPoint) {
        guard let card = cardView, !cardItemLabels.isEmpty else { return }
        let ptInCard = sourceView.convert(point, to: card)
        let itemW = card.bounds.width / CGFloat(cardItemLabels.count)
        let rawIdx = Int(floor(ptInCard.x / itemW))
        let clamped = max(0, min(cardItemLabels.count - 1, rawIdx))
        if clamped != selectedCardIndex {
            selectedCardIndex = clamped
            updateCardSelectionHighlight()
            Self.triggerGlobalSelectionHaptic()
        }
    }

    public func consumeExternalCardSelection() -> String? {
        let chosen: String? = (selectedCardIndex < cardOptionsActive.count) ? cardOptionsActive[selectedCardIndex] : nil
        dismissCard()
        return chosen
    }

    public func dismissExternalCard() {
        dismissCard()
    }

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

    /// Commits this key immediately when the user's other thumb presses the next key (fast rollover typing!).
    private func flushPrimaryTapForRollover() {
        guard !didFlushByRollover, behavior == .standard, activeGesture == .primary else { return }
        didFlushByRollover = true
        cancelTimers()
        ReusableKeyCalloutView.shared.hide()
        isKeyHighlighted = false
        updateAppearance()
        onTap?()
    }

    private func setupView() {
        isExclusiveTouch = false
        isMultipleTouchEnabled = true
        layer.cornerRadius = KeyboardTheme.keyCornerRadius
        layer.borderWidth = 0.5
        layer.borderColor = KeyboardTheme.keyRimColor.cgColor
        layer.shadowOpacity = 0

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
            let hintH: CGFloat = min(11.5, h * 0.25)
            hintLabel.frame = CGRect(x: 1, y: 2.0, width: w - 2, height: hintH)
            primaryLabel.frame = CGRect(x: 1, y: hintH - 2.5, width: w - 2, height: h - hintH + 1.0)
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
            fill = isKeyHighlighted ? KeyboardTheme.keyNormalHighlight : KeyboardTheme.keyNormalFill
        case .function:
            if isToggledOn {
                fill = KeyboardTheme.effectiveIsDark
                    ? UIColor(white: 1.0, alpha: 0.42)
                    : UIColor(white: 1.0, alpha: 0.96)
            } else {
                fill = isKeyHighlighted ? KeyboardTheme.keyFunctionHighlight : KeyboardTheme.keyFunctionFill
            }
        case .accent:
            fill = isKeyHighlighted ? KeyboardTheme.keyAccentHighlight : KeyboardTheme.keyAccentFill
        case .borderless:
            fill = isKeyHighlighted ? UIColor(white: 1.0, alpha: 0.14) : .clear
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backgroundColor = fill
        layer.borderWidth = (keyStyle == .borderless) ? 0 : 0.5
        layer.borderColor = (keyStyle == .borderless) ? nil : KeyboardTheme.keyRimColor.cgColor
        CATransaction.commit()
        hintLabel.textColor = (activeGesture == .swipeUp || activeGesture == .longPressCard)
            ? KeyboardTheme.secondaryHintActive
            : KeyboardTheme.secondaryHintText
        bottomHintLabel.textColor = (activeGesture == .swipeDown)
            ? KeyboardTheme.secondaryHintActive
            : KeyboardTheme.mutedText
        let activeForeground = (keyStyle == .accent) ? KeyboardTheme.keyAccentTextColor : KeyboardTheme.primaryText
        if primaryAttributedTitle == nil {
            primaryLabel.textColor = (activeGesture != .primary) ? KeyboardTheme.mutedText : activeForeground
        }
        iconView.tintColor = activeForeground
    }

    // MARK: - Touch Handling

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard let touch = touches.first else { return }

        // Instant two-thumb rollover: flush any previously held letter key before starting this key!
        if let prev = Self.activePrimaryKey, prev !== self {
            prev.flushPrimaryTapForRollover()
            Self.activePrimaryKey = nil
        }

        cancelTimers()
        dismissCard()
        touchStartPoint = touch.location(in: self)
        activeGesture = .primary
        didFlushByRollover = false
        isSwipeLeftClearActive = false
        backspaceSwipeLastX = touchStartPoint.x
        backspaceSwipeAccumX = 0
        backspaceSwipeTotalSteps = 0
        isTrackpadActive = false
        trackpadAccumulatedX = 0
        lastTrackpadX = touchStartPoint.x
        repeatTickCount = 0

        isKeyHighlighted = true
        updateAppearance()
        triggerLightHaptic()

        let cfg = CustomConfigStore.shared.config

        switch behavior {
        case .standard:
            Self.activePrimaryKey = self
            // Show classic iOS/Sogou tear-drop callout bubble (Screenshot 1!)
            if showsPopup && !primaryTitle.isEmpty {
                showCallout(text: primaryTitle, accented: false)
            }
            let hasLongPress = !longPressCardOptions.isEmpty || (onLongPress != nil) || (secondaryOutput != nil && onSecondary != nil)
            if hasLongPress {
                let dur = max(0.18, min(0.55, cfg.longPressDuration))
                longPressTimer = Timer.scheduledTimer(withTimeInterval: dur, repeats: false) { [weak self] _ in
                    self?.presentLongPressCard()
                }
            }

        case .backspace:
            ReusableKeyCalloutView.shared.hide()
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.28, repeats: false) { [weak self] _ in
                self?.startBackspaceRepeat()
            }

        case .spaceTrackpad:
            ReusableKeyCalloutView.shared.hide()
            longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self] _ in
                self?.enterTrackpadMode()
            }

        case .shift:
            ReusableKeyCalloutView.shared.hide()
            break
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        guard let touch = touches.first, !didFlushByRollover else { return }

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
            let verticalDominant = abs(dy) > abs(dx) * 1.15
            if dy <= -threshold && verticalDominant && secondaryOutput != nil && onSecondary != nil {
                if activeGesture != .swipeUp {
                    longPressTimer?.invalidate()
                    longPressTimer = nil
                    activeGesture = .swipeUp
                    updateAppearance()
                    triggerSelectionHaptic()
                    if let sec = secondaryOutput, showsPopup {
                        showCallout(text: sec, accented: true)
                    }
                }
            } else if dy >= threshold && verticalDominant && cfg.enableSwipeDown && swipeDownOutput != nil && onSwipeDown != nil {
                if activeGesture != .swipeDown {
                    longPressTimer?.invalidate()
                    longPressTimer = nil
                    activeGesture = .swipeDown
                    updateAppearance()
                    triggerSelectionHaptic()
                    if let down = swipeDownOutput, showsPopup {
                        showCallout(text: down, accented: true)
                    }
                }
            } else if abs(dy) < threshold * 0.55 && (activeGesture == .swipeUp || activeGesture == .swipeDown) {
                activeGesture = .primary
                updateAppearance()
                if showsPopup && !primaryTitle.isEmpty {
                    showCallout(text: primaryTitle, accented: false)
                }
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
        if Self.activePrimaryKey === self {
            Self.activePrimaryKey = nil
            ReusableKeyCalloutView.shared.hide()
        }

        let alreadyFlushed = didFlushByRollover
        let hadRepeat = (repeatTimer != nil)
        let wasSwipeClear = isSwipeLeftClearActive
        let wasTrackpad = isTrackpadActive
        let finalGesture = activeGesture
        let chosenOption: String? = (finalGesture == .longPressCard && selectedCardIndex < cardOptionsActive.count)
            ? cardOptionsActive[selectedCardIndex]
            : nil

        cancelTimers()
        dismissCard()

        isKeyHighlighted = false
        activeGesture = .primary
        didFlushByRollover = false
        isSwipeLeftClearActive = false
        isTrackpadActive = false
        if primaryAttributedTitle == nil && symbolIconName == nil {
            primaryLabel.text = primaryTitle
        }
        updateAppearance()

        if alreadyFlushed { return }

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
        if Self.activePrimaryKey === self {
            Self.activePrimaryKey = nil
            ReusableKeyCalloutView.shared.hide()
        }
        let wasTrackpad = isTrackpadActive
        cancelTimers()
        dismissCard()
        isKeyHighlighted = false
        activeGesture = .primary
        didFlushByRollover = false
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

    // MARK: - Tear-Drop Callout & Long-Press Floating Card

    private func showCallout(text: String, accented: Bool) {
        guard let host = findPopupHostView() else { return }
        let keyRectInHost = convert(bounds, to: host)
        ReusableKeyCalloutView.shared.show(above: keyRectInHost, in: host, text: text, accented: accented)
    }

    private func presentLongPressCard() {
        guard activeGesture == .primary, !didFlushByRollover else { return }
        var options = longPressCardOptions
        if options.isEmpty, let fallback = longPressOutput ?? secondaryOutput, !fallback.isEmpty {
            options = [fallback]
        }
        guard !options.isEmpty else { return }
        ReusableKeyCalloutView.shared.hide()
        activeGesture = .longPressCard
        updateAppearance()
        triggerSelectionHaptic()
        buildCardOverlay(options: options)
    }

    private func buildCardOverlay(options: [String]) {
        guard let host = findPopupHostView() else { return }
        dismissCard()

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
                lbl.textColor = KeyboardTheme.popupCardSelectedText
            } else {
                lbl.backgroundColor = .clear
                lbl.textColor = KeyboardTheme.primaryText.withAlphaComponent(0.82)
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
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.068, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            self.repeatTickCount += 1
            self.onRepeatTick?()
            if self.repeatTickCount == 10 {
                timer.invalidate()
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.042, repeats: true) { [weak self] inner in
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
        if Self.hapticLight == nil {
            let g = UIImpactFeedbackGenerator(style: .light)
            g.prepare()
            Self.hapticLight = g
        }
        Self.hapticLight?.impactOccurred(intensity: 0.32)
    }

    private func triggerSelectionHaptic() {
        guard KeyboardSettings.shared.hapticFeedbackEnabled else { return }
        if Self.hapticSelection == nil {
            let g = UISelectionFeedbackGenerator()
            g.prepare()
            Self.hapticSelection = g
        }
        Self.hapticSelection?.selectionChanged()
    }
}
