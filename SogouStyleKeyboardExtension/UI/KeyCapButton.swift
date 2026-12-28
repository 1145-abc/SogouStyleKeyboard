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

/// Feather-light, zero-latency custom key control optimized for 120Hz fast two-thumb typing:
/// - Explicit `shadowPath` to eliminate offscreen Core Animation shadow passes
/// - Pre-warmed ultra-crisp micro haptic
/// - Instant long-press punctuation trigger (0.22s, fires immediately without waiting for finger lift)
/// - Crisp 13pt swipe-up & swipe-down gestures
/// - Backspace left-swipe fast delete (with right-swipe restore) + long-press repeat delete
/// - Spacebar long-press drag cursor trackpad
public final class KeyCapButton: UIControl {

    private enum ActiveGesture {
        case primary
        case swipeUp
        case swipeDown
        case longPress
    }

    public var keyStyle: KeyCapStyle = .regular {
        didSet { updateAppearance() }
    }

    public var behavior: KeyCapBehavior = .standard
    public var showsPopup: Bool = true
    public var secondaryOutput: String?
    public var swipeDownOutput: String?
    public var longPressOutput: String?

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

    /// Optional SF Symbol icon rendered cleanly in the center (for Shift, Backspace, Space).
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
    private var popupView: UIView?
    private var popupLabel: UILabel?

    private var touchStartPoint: CGPoint = .zero
    private var activeGesture: ActiveGesture = .primary
    private var didFireLongPressImmediately: Bool = false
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
        dismissPopup()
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
        layer.shadowOpacity = 0.24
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
        // Explicit shadowPath prevents Core Animation offscreen rendering (crucial for light 120Hz feel!)
        if keyStyle == .borderless {
            layer.shadowOpacity = 0
            layer.shadowPath = nil
        } else {
            layer.shadowOpacity = 0.24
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
        if didFireLongPressImmediately {
            backgroundColor = KeyboardTheme.keyInstantFlashFill
            hintLabel.textColor = KeyboardTheme.secondaryHintActive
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
        hintLabel.textColor = (activeGesture == .swipeUp || activeGesture == .longPress)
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
        touchStartPoint = touch.location(in: self)
        activeGesture = .primary
        didFireLongPressImmediately = false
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
            if showsPopup && cfg.showKeyPopup && !primaryTitle.isEmpty {
                showPopup(text: primaryTitle)
            }
            let hasLongPressAction = (onLongPress != nil) || (secondaryOutput != nil && onSecondary != nil)
            if hasLongPressAction {
                // Fast, crisp long-press (default 0.22s) that fires IMMEDIATELY!
                let dur = max(0.16, min(0.55, cfg.longPressDuration))
                longPressTimer = Timer.scheduledTimer(withTimeInterval: dur, repeats: false) { [weak self] _ in
                    self?.fireImmediateLongPress()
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
        if didFireLongPressImmediately { return }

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
                    if let sec = secondaryOutput {
                        updatePopup(text: sec, accented: true)
                    }
                }
            } else if dy >= threshold && cfg.enableSwipeDown && swipeDownOutput != nil && onSwipeDown != nil {
                if activeGesture != .swipeDown {
                    longPressTimer?.invalidate()
                    longPressTimer = nil
                    activeGesture = .swipeDown
                    updateAppearance()
                    triggerSelectionHaptic()
                    if let down = swipeDownOutput {
                        updatePopup(text: down, accented: true)
                    }
                }
            } else if abs(dy) < threshold * 0.45 && (activeGesture == .swipeUp || activeGesture == .swipeDown) {
                activeGesture = .primary
                updateAppearance()
                updatePopup(text: primaryTitle, accented: false)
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
        let alreadyFiredLP = didFireLongPressImmediately
        let finalGesture = activeGesture

        cancelTimers()
        dismissPopup()

        isHighlighted = false
        activeGesture = .primary
        didFireLongPressImmediately = false
        isSwipeLeftClearActive = false
        isTrackpadActive = false
        if primaryAttributedTitle == nil && symbolIconName == nil {
            primaryLabel.text = primaryTitle
        }
        updateAppearance()

        switch behavior {
        case .standard:
            if alreadyFiredLP { return }
            switch finalGesture {
            case .swipeUp:
                onSecondary?()
            case .swipeDown:
                onSwipeDown?()
            case .longPress:
                if let lp = onLongPress { lp() } else { onSecondary?() }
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
        dismissPopup()
        isHighlighted = false
        activeGesture = .primary
        didFireLongPressImmediately = false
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

    // MARK: - Gesture Helpers

    /// Fires long-press symbol IMMEDIATELY when hold threshold (0.22s) hits — zero sluggish waiting!
    private func fireImmediateLongPress() {
        guard activeGesture == .primary, !didFireLongPressImmediately else { return }
        didFireLongPressImmediately = true
        activeGesture = .longPress
        updateAppearance()
        triggerSelectionHaptic()
        if let label = longPressOutput ?? secondaryOutput {
            updatePopup(text: label, accented: true)
        }
        if let lp = onLongPress {
            lp()
        } else {
            onSecondary?()
        }
    }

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

    // MARK: - Lightweight Popup (zero heavy shadow blur)

    private func showPopup(text: String) {
        guard showsPopup && CustomConfigStore.shared.config.showKeyPopup else { return }
        guard let host = findPopupHostView() else { return }
        dismissPopup()

        let keyRectInHost = convert(bounds, to: host)
        let bubbleWidth = max(bounds.width * 1.28, 42)
        let bubbleHeight: CGFloat = 48
        let centerX = min(max(keyRectInHost.midX, bubbleWidth / 2 + 4), host.bounds.width - bubbleWidth / 2 - 4)
        let bubbleFrame = CGRect(
            x: centerX - bubbleWidth / 2,
            y: keyRectInHost.minY - bubbleHeight - 5,
            width: bubbleWidth,
            height: bubbleHeight
        )

        let bubble = UIView(frame: bubbleFrame)
        bubble.backgroundColor = KeyboardTheme.popupFill
        bubble.layer.cornerRadius = 9
        bubble.isUserInteractionEnabled = false

        let label = UILabel(frame: bubble.bounds)
        label.text = text
        label.textAlignment = .center
        label.font = .systemFont(ofSize: text.count > 1 ? 17 : 25, weight: .regular)
        label.textColor = KeyboardTheme.primaryText
        bubble.addSubview(label)

        host.addSubview(bubble)
        popupView = bubble
        popupLabel = label
    }

    private func updatePopup(text: String, accented: Bool) {
        if popupView == nil && showsPopup && CustomConfigStore.shared.config.showKeyPopup {
            showPopup(text: text)
        }
        popupLabel?.text = text
        popupLabel?.font = .systemFont(ofSize: text.count > 1 ? 17 : 25, weight: .regular)
        popupLabel?.textColor = accented ? KeyboardTheme.secondaryHintActive : KeyboardTheme.primaryText
    }

    private func dismissPopup() {
        popupView?.removeFromSuperview()
        popupView = nil
        popupLabel = nil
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
