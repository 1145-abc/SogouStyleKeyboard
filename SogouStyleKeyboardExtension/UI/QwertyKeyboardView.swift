import UIKit

public enum ShiftState {
    case lowercase
    case shifted
    case capsLocked
}

/// Minimalist Sogou iOS 26-Key layout in airy dark frosted glass style.
/// Row 1 (Q-P): default swipe-up / instant long-press -> 1 2 3 4 5 6 7 8 9 0
/// Row 2 (A-L): default swipe-up / instant long-press -> ~ / : ; ( ) @ “ ” (with symmetric anti-mistouch side margins)
/// Row 3: Shift | Z(-) X(_) C(#) V(?) B(!) N(，) M(。) | Backspace (left-swipe fast delete, long-press repeat)
/// Row 4 (strict order): 符 | 123 | ，(上划/长按 。) | 空格(长按拖动移光标) | 中英 | 回车(自适应)
public final class QwertyKeyboardView: UIView {

    public var onLetterTap: ((String) -> Void)?
    public var onCustomAction: ((KeyCustomAction) -> Void)?
    public var onShiftTap: (() -> Void)?
    public var onShiftDoubleTap: (() -> Void)?
    public var onBackspaceTap: (() -> Void)?
    public var onBackspaceRepeat: (() -> Void)?
    public var onBackspaceSwipeStart: (() -> Void)?
    public var onBackspaceSwipeDelta: ((Int) -> Void)?
    public var onBackspaceSwipeEnd: ((Int) -> Void)?
    public var onSwitchToSymbols: (() -> Void)?
    public var onSwitchToNumpad: (() -> Void)?
    public var onCommaTap: (() -> Void)?
    public var onCommaSecondaryPeriod: (() -> Void)?
    public var onSpaceTap: (() -> Void)?
    public var onSpaceTrackpadStart: (() -> Void)?
    public var onSpaceTrackpadMove: ((Int) -> Void)?
    public var onSpaceTrackpadEnd: (() -> Void)?
    public var onToggleLanguage: (() -> Void)?
    public var onNextKeyboard: (() -> Void)?
    public var onReturnTap: (() -> Void)?

    private struct LetterSpec {
        let letter: String
        let defaultSecondary: String
    }

    private let row1Specs: [LetterSpec] = [
        .init(letter: "q", defaultSecondary: "1"), .init(letter: "w", defaultSecondary: "2"),
        .init(letter: "e", defaultSecondary: "3"), .init(letter: "r", defaultSecondary: "4"),
        .init(letter: "t", defaultSecondary: "5"), .init(letter: "y", defaultSecondary: "6"),
        .init(letter: "u", defaultSecondary: "7"), .init(letter: "i", defaultSecondary: "8"),
        .init(letter: "o", defaultSecondary: "9"), .init(letter: "p", defaultSecondary: "0")
    ]

    private let row2Specs: [LetterSpec] = [
        .init(letter: "a", defaultSecondary: "~"), .init(letter: "s", defaultSecondary: "/"),
        .init(letter: "d", defaultSecondary: ":"), .init(letter: "f", defaultSecondary: ";"),
        .init(letter: "g", defaultSecondary: "("), .init(letter: "h", defaultSecondary: ")"),
        .init(letter: "j", defaultSecondary: "@"), .init(letter: "k", defaultSecondary: "“"),
        .init(letter: "l", defaultSecondary: "”")
    ]

    private let row3Specs: [LetterSpec] = [
        .init(letter: "z", defaultSecondary: "-"), .init(letter: "x", defaultSecondary: "_"),
        .init(letter: "c", defaultSecondary: "#"), .init(letter: "v", defaultSecondary: "?"),
        .init(letter: "b", defaultSecondary: "!"), .init(letter: "n", defaultSecondary: "，"),
        .init(letter: "m", defaultSecondary: "。")
    ]

    private var row1Buttons: [KeyCapButton] = []
    private var row2Buttons: [KeyCapButton] = []
    private var row3Buttons: [KeyCapButton] = []
    private let row2LeftDeadZone = UIView()
    private let row2RightDeadZone = UIView()

    private let shiftButton = KeyCapButton()
    private let backspaceButton = KeyCapButton()

    // Row 4 strict order: 符、123、，、空格、中英、回车
    private let symbolButton = KeyCapButton()
    private let numpadButton = KeyCapButton()
    private let commaButton = KeyCapButton()
    private let spaceButton = KeyCapButton()
    private let langButton = KeyCapButton()
    private let returnButton = KeyCapButton()

    private final class TouchSession {
        var key: KeyCapButton
        var startPoint: CGPoint
        var startTime: CFAbsoluteTime
        var wasOutsideFrame: Bool
        var wasSlideCorrected: Bool = false
        var gesture: KeyVisualGesture = .primary
        var didFlush: Bool = false
        var isSwipeLeftClearActive: Bool = false
        var isTrackpadActive: Bool = false
        var lastX: CGFloat
        var accumX: CGFloat = 0
        var totalSteps: Int = 0
        var repeatCount: Int = 0
        var longPressTimer: Timer?
        var repeatTimer: Timer?

        init(key: KeyCapButton, startPoint: CGPoint, startTime: CFAbsoluteTime, wasOutsideFrame: Bool) {
            self.key = key
            self.startPoint = startPoint
            self.startTime = startTime
            self.wasOutsideFrame = wasOutsideFrame
            self.lastX = startPoint.x
        }

        func cancelTimers() {
            longPressTimer?.invalidate()
            longPressTimer = nil
            repeatTimer?.invalidate()
            repeatTimer = nil
        }
    }

    private var currentShiftState: ShiftState = .lowercase
    private var currentLanguageMode: InputLanguageMode = .chinese
    private var isComposingPinyin: Bool = false
    private var hasAppliedLanguageAppearance: Bool = false
    private var allInteractiveButtons: [KeyCapButton] = []
    private var activeTouches: [ObjectIdentifier: TouchSession] = [:]
    private var lastShiftTapTimestamp: CFAbsoluteTime = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = KeyboardTheme.touchCaptureClear
        buildKeys()
        applyCustomConfig(CustomConfigStore.shared.config)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
        backgroundColor = KeyboardTheme.touchCaptureClear
        buildKeys()
        applyCustomConfig(CustomConfigStore.shared.config)
    }

    deinit {
        cancelAllActiveTouches()
    }

    public func cancelAllActiveTouches() {
        for session in activeTouches.values {
            session.cancelTimers()
            session.key.dismissExternalCard()
            session.key.setExternalVisualState(pressed: false, gesture: .primary, swipeClear: false, trackpad: false)
        }
        activeTouches.removeAll()
        KeyCapButton.hideGlobalCallout()
    }

    /// Unified multi-touch routing: QwertyKeyboardView itself handles ALL concurrent touches cleanly
    /// (zero UIControl single-touch conflicts, zero inter-key dead zones, instant two-thumb rollover!).
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else {
            return nil
        }
        // Only ignore the outermost 3pt bezel edge on Row 2 so A & L always trigger effortlessly
        if let firstR2 = row2Buttons.first,
           point.y >= firstR2.frame.minY && point.y <= firstR2.frame.maxY,
           (point.x < 3 || point.x > bounds.width - 3) {
            return nil
        }
        return self
    }

    public func keyButton(at point: CGPoint) -> KeyCapButton? {
        return nearestKey(to: point, maxGapDistance: 36.0)
    }

    /// Per-key ergonomic hit-center offsets (pt) calibrated from 62 real typing logs (10,282 taps on 402x276).
    /// Damped to ~45% of measured mean (dx, dy) and clamped to ±4.5pt X / ±3.8pt Y so neighbors are never swallowed.
    private static let calibratedKeyOffsets: [String: (dx: CGFloat, dy: CGFloat)] = [
        // Row 1 (thumb reaches up -> lands low; outer Q/P pull inward)
        "q": ( 4.5,  2.7), "w": ( 1.7,  2.3), "e": ( 1.2,  2.0), "r": (-1.2,  3.6), "t": (-0.1,  2.9),
        "y": ( 0.6,  3.2), "u": ( 1.2,  2.1), "i": ( 1.0,  1.0), "o": (-1.6,  0.5), "p": (-4.5,  3.2),
        // Row 2 (home row -> near-zero Y; F left-biased, G right-biased toward H)
        "a": ( 0.0,  0.3), "s": ( 0.2,  1.1), "d": ( 0.3, -0.5), "f": (-3.2,  1.6), "g": ( 2.4,  1.0),
        "h": ( 0.3,  0.0), "j": ( 0.2,  1.5), "k": ( 1.6,  0.2), "l": ( 0.4, -0.2),
        // Row 3 (thumb reaches down -> lands high; Z pulls right toward X, N pulls left toward B)
        "z": ( 4.3, -2.0), "x": (-1.4, -2.8), "c": (-0.5, -3.8), "v": ( 0.9, -2.2),
        "b": ( 0.0, -2.9), "n": (-2.1, -0.9), "m": (-1.2, -1.2),
        // Function keys
        "backspace": (-2.5, -0.9),
        "space": ( 4.5, -2.6)
    ]

    private func calibratedHitFrame(for btn: KeyCapButton) -> CGRect {
        let keyId: String?
        if btn.isLetterKey {
            keyId = btn.primaryTitle.lowercased()
        } else if btn.behavior == .backspace {
            keyId = "backspace"
        } else if btn.behavior == .spaceTrackpad {
            keyId = "space"
        } else {
            keyId = nil
        }
        guard let id = keyId, let offset = Self.calibratedKeyOffsets[id] else {
            return btn.frame
        }
        let sx = bounds.width > 0 ? (bounds.width / 402.0) : 1.0
        let sy = bounds.height > 0 ? (bounds.height / 276.0) : 1.0
        return btn.frame.offsetBy(dx: offset.dx * sx, dy: offset.dy * sy)
    }

    private func nearestKey(to point: CGPoint, maxGapDistance: CGFloat = 44.0) -> KeyCapButton? {
        // 1. Check calibrated hit frames; if boundary overlap occurs (1-4pt), break ties by distance to calibrated anchor.
        var bestInsideBtn: KeyCapButton?
        var bestInsideDistSq: CGFloat = .greatestFiniteMagnitude
        for btn in allInteractiveButtons where !btn.isHidden {
            let cf = calibratedHitFrame(for: btn)
            if cf.contains(point) {
                let insetX = min(14.0, cf.width * 0.5)
                let anchorX = min(max(point.x, cf.minX + insetX), cf.maxX - insetX)
                let anchorY = cf.midY
                let dx = point.x - anchorX
                let dy = point.y - anchorY
                let dSq = dx * dx + dy * dy
                if dSq < bestInsideDistSq {
                    bestInsideDistSq = dSq
                    bestInsideBtn = btn
                }
            }
        }
        if let hit = bestInsideBtn {
            return hit
        }

        // 2. Inter-key gap lookup against calibrated frames (no fixed downward bias that hurts Row 3).
        var bestBtn: KeyCapButton?
        var bestDistSq: CGFloat = maxGapDistance * maxGapDistance
        for btn in allInteractiveButtons where !btn.isHidden {
            let cf = calibratedHitFrame(for: btn)
            let dx = max(0, max(cf.minX - point.x, point.x - cf.maxX))
            let dy = max(0, max(cf.minY - point.y, point.y - cf.maxY))
            let dSq = dx * dx + dy * dy
            if dSq < bestDistSq {
                bestDistSq = dSq
                bestBtn = btn
            }
        }
        return bestBtn
    }

    // MARK: - Unified Multi-Touch Engine (Native iOS / Sogou Feel)

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = CFAbsoluteTimeGetCurrent()
        let cfg = CustomConfigStore.shared.config

        for touch in touches {
            let pt = touch.location(in: self)
            guard let btn = nearestKey(to: pt) else { continue }

            // Instant two-thumb rollover:
            // 1) If user is holding Shift with one thumb and presses a letter with the other thumb,
            //    immediately commit Shift first so Hold-Shift + Tap-Letter produces uppercase!
            // 2) If user is holding a previous primary letter key, flush it before activating this key!
            for other in activeTouches.values where other.key !== btn && !other.didFlush {
                if other.key.behavior == .shift && btn.behavior == .standard {
                    other.didFlush = true
                    other.cancelTimers()
                    other.key.onTap?()
                } else if other.key.behavior == .standard && other.gesture == .primary {
                    flushSessionForRollover(other)
                }
            }

            let id = ObjectIdentifier(touch)
            let session = TouchSession(key: btn, startPoint: pt, startTime: now, wasOutsideFrame: !btn.frame.contains(pt))
            activeTouches[id] = session

            btn.setExternalVisualState(pressed: true, gesture: .primary)
            KeyCapButton.triggerGlobalLightHaptic()

            switch btn.behavior {
            case .standard:
                if btn.showsPopup && !btn.primaryTitle.isEmpty {
                    btn.showExternalCallout(text: btn.primaryTitle, accented: false)
                }
                let hasLongPress = !btn.longPressCardOptions.isEmpty || (btn.onLongPress != nil) || (btn.secondaryOutput != nil && btn.onSecondary != nil)
                if hasLongPress {
                    let dur = max(0.22, min(0.55, cfg.longPressDuration))
                    session.longPressTimer = Timer.scheduledTimer(withTimeInterval: dur, repeats: false) { [weak self, weak session] _ in
                        guard let self = self, let session = session, !session.didFlush, session.gesture == .primary else { return }
                        if session.key.presentExternalLongPressCard() {
                            session.gesture = .longPressCard
                        }
                    }
                }

            case .backspace:
                KeyCapButton.hideGlobalCallout()
                session.longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.28, repeats: false) { [weak self, weak session] _ in
                    guard let self = self, let session = session, !session.isSwipeLeftClearActive else { return }
                    self.startBackspaceRepeat(for: session)
                }

            case .spaceTrackpad:
                KeyCapButton.hideGlobalCallout()
                session.longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self, weak session] _ in
                    guard let self = self, let session = session else { return }
                    self.enterTrackpadMode(for: session)
                }

            case .shift:
                KeyCapButton.hideGlobalCallout()
            }
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = CFAbsoluteTimeGetCurrent()
        let cfg = CustomConfigStore.shared.config
        let threshold = max(14.0, min(32.0, cfg.swipeThreshold))

        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let session = activeTouches[id], !session.didFlush else { continue }
            let pt = touch.location(in: self)

            if session.gesture == .longPressCard {
                session.key.updateExternalCardSelection(in: self, point: pt)
                continue
            }

            let dx = pt.x - session.startPoint.x
            let dy = pt.y - session.startPoint.y

            switch session.key.behavior {
            case .standard:
                let verticalDominant = abs(dy) > abs(dx) * 1.2
                if dy <= -threshold && verticalDominant && session.key.secondaryOutput != nil && session.key.onSecondary != nil {
                    if session.gesture != .swipeUp {
                        session.cancelTimers()
                        session.gesture = .swipeUp
                        session.key.setExternalVisualState(pressed: true, gesture: .swipeUp)
                        KeyCapButton.triggerGlobalSelectionHaptic()
                        if let sec = session.key.secondaryOutput, session.key.showsPopup {
                            session.key.showExternalCallout(text: sec, accented: true)
                        }
                    }
                } else if dy >= threshold && verticalDominant && cfg.enableSwipeDown && session.key.swipeDownOutput != nil && session.key.onSwipeDown != nil {
                    if session.gesture != .swipeDown {
                        session.cancelTimers()
                        session.gesture = .swipeDown
                        session.key.setExternalVisualState(pressed: true, gesture: .swipeDown)
                        KeyCapButton.triggerGlobalSelectionHaptic()
                        if let down = session.key.swipeDownOutput, session.key.showsPopup {
                            session.key.showExternalCallout(text: down, accented: true)
                        }
                    }
                } else if abs(dy) < threshold * 0.55 && (session.gesture == .swipeUp || session.gesture == .swipeDown) {
                    session.gesture = .primary
                    session.key.setExternalVisualState(pressed: true, gesture: .primary)
                    if session.key.showsPopup && !session.key.primaryTitle.isEmpty {
                        session.key.showExternalCallout(text: session.key.primaryTitle, accented: false)
                    }
                } else if session.gesture == .primary && session.key.isLetterKey && abs(dy) < 16 && (now - session.startTime) < 0.18 {
                    // Native iOS / Sogou slide-to-correct: if thumb lands slightly off and slides onto adjacent letter key, smoothly snap!
                    if let target = allInteractiveButtons.first(where: { $0.isLetterKey && !$0.isHidden && $0.frame.contains(pt) }),
                       target !== session.key {
                        session.cancelTimers()
                        session.key.setExternalVisualState(pressed: false, gesture: .primary)
                        session.key = target
                        session.startPoint = pt
                        session.wasSlideCorrected = true
                        session.wasOutsideFrame = false
                        target.setExternalVisualState(pressed: true, gesture: .primary)
                        if target.showsPopup && !target.primaryTitle.isEmpty {
                            target.showExternalCallout(text: target.primaryTitle, accented: false)
                        }
                    }
                }

            case .backspace:
                if session.repeatTimer == nil {
                    if !session.isSwipeLeftClearActive && dx <= -16 {
                        session.cancelTimers()
                        session.isSwipeLeftClearActive = true
                        session.lastX = pt.x
                        session.accumX = 0
                        session.totalSteps = 0
                        session.key.setExternalVisualState(pressed: true, swipeClear: true)
                        KeyCapButton.triggerGlobalSelectionHaptic()
                        session.key.onBackspaceSwipeStart?()
                    }
                    if session.isSwipeLeftClearActive {
                        let deltaX = session.lastX - pt.x
                        session.lastX = pt.x
                        session.accumX += deltaX
                        let stepDist: CGFloat = 10.5
                        let steps = Int(session.accumX / stepDist)
                        if steps != 0 {
                            session.accumX -= CGFloat(steps) * stepDist
                            session.totalSteps += steps
                            session.key.onBackspaceSwipeDelta?(steps)
                            KeyCapButton.triggerGlobalSelectionHaptic()
                        }
                    }
                }

            case .spaceTrackpad:
                if !session.isTrackpadActive && abs(dx) >= 16 {
                    enterTrackpadMode(for: session)
                }
                if session.isTrackpadActive {
                    let delta = pt.x - session.lastX
                    session.lastX = pt.x
                    session.accumX += delta
                    let stepThreshold: CGFloat = 10.0
                    let steps = Int(session.accumX / stepThreshold)
                    if steps != 0 {
                        session.accumX -= CGFloat(steps) * stepThreshold
                        session.key.onTrackpadMove?(steps)
                        KeyCapButton.triggerGlobalSelectionHaptic()
                    }
                }

            case .shift:
                break
            }
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let session = activeTouches.removeValue(forKey: id) else { continue }
            finishSession(session, cancelled: false, endPoint: touch.location(in: self))
        }
        updateCalloutAfterTouchRemoval()
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let session = activeTouches.removeValue(forKey: id) else { continue }
            finishSession(session, cancelled: true, endPoint: touch.location(in: self))
        }
        updateCalloutAfterTouchRemoval()
    }

    private func recordTouchDiagnostic(
        for session: TouchSession,
        at point: CGPoint,
        cancelledRecovered: Bool = false,
        rollover: Bool = false
    ) {
        let key = session.key
        let keyId: String?
        if key.isLetterKey {
            keyId = key.primaryTitle.lowercased()
        } else if key.behavior == .backspace {
            keyId = "backspace"
        } else if key.behavior == .spaceTrackpad {
            keyId = "space"
        } else {
            keyId = nil
        }
        guard let id = keyId, !id.isEmpty else { return }
        let dx = point.x - key.frame.midX
        let dy = point.y - key.frame.midY
        TypingDiagnosticsStore.shared.recordKeyTouch(
            keyId: id,
            dx: dx,
            dy: dy,
            wasOutsideFrame: session.wasOutsideFrame,
            wasSlideCorrected: session.wasSlideCorrected,
            wasCancelledRecovered: cancelledRecovered,
            wasRollover: rollover
        )
    }

    private func flushSessionForRollover(_ session: TouchSession) {
        guard !session.didFlush else { return }
        session.didFlush = true
        session.cancelTimers()
        session.key.dismissExternalCard()
        session.key.setExternalVisualState(pressed: false, gesture: .primary)
        KeyCapButton.hideGlobalCallout()
        recordTouchDiagnostic(for: session, at: session.startPoint, rollover: true)
        session.key.onTap?()
    }

    private func finishSession(_ session: TouchSession, cancelled: Bool, endPoint: CGPoint) {
        let hadRepeat = (session.repeatTimer != nil)
        let wasSwipeClear = session.isSwipeLeftClearActive
        let wasTrackpad = session.isTrackpadActive
        let finalGesture = session.gesture
        let chosenCardOption: String? = (finalGesture == .longPressCard) ? session.key.consumeExternalCardSelection() : nil

        session.cancelTimers()
        session.key.dismissExternalCard()
        session.key.setExternalVisualState(pressed: false, gesture: .primary, swipeClear: false, trackpad: false)

        if session.didFlush { return }

        if cancelled {
            // Anti-drop recovery: if iOS cancels a quick tap (< 160ms, < 14pt drift) on a letter key near an edge, still commit it!
            let elapsed = CFAbsoluteTimeGetCurrent() - session.startTime
            let dist = hypot(endPoint.x - session.startPoint.x, endPoint.y - session.startPoint.y)
            if session.key.behavior == .standard && session.key.isLetterKey && finalGesture == .primary && elapsed < 0.16 && dist < 14.0 {
                recordTouchDiagnostic(for: session, at: session.startPoint, cancelledRecovered: true)
                session.key.onTap?()
            } else if wasTrackpad {
                session.key.onTrackpadEnd?()
            }
            return
        }

        switch session.key.behavior {
        case .standard:
            switch finalGesture {
            case .swipeUp:
                session.key.onSecondary?()
            case .swipeDown:
                session.key.onSwipeDown?()
            case .longPressCard:
                if let opt = chosenCardOption, let handler = session.key.onLongPressSelectOption {
                    handler(opt)
                } else if let lp = session.key.onLongPress {
                    lp()
                } else {
                    session.key.onSecondary?()
                }
            case .primary:
                recordTouchDiagnostic(for: session, at: session.startPoint)
                session.key.onTap?()
            }

        case .backspace:
            if wasSwipeClear {
                if let swipeEnd = session.key.onBackspaceSwipeEnd {
                    swipeEnd(session.totalSteps)
                } else {
                    session.key.onSwipeLeft?()
                }
            } else if !hadRepeat {
                recordTouchDiagnostic(for: session, at: session.startPoint)
                session.key.onTap?()
            }

        case .spaceTrackpad:
            if wasTrackpad {
                session.key.onTrackpadEnd?()
            } else {
                recordTouchDiagnostic(for: session, at: session.startPoint)
                session.key.onTap?()
            }

        case .shift:
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastShiftTapTimestamp < 0.28, let doubleTap = session.key.onDoubleTap {
                lastShiftTapTimestamp = 0
                doubleTap()
            } else {
                lastShiftTapTimestamp = now
                session.key.onTap?()
            }
        }
    }

    private func updateCalloutAfterTouchRemoval() {
        if let remaining = activeTouches.values.first(where: { !$0.didFlush && $0.key.behavior == .standard && $0.gesture == .primary && $0.key.showsPopup && !$0.key.primaryTitle.isEmpty }) {
            remaining.key.showExternalCallout(text: remaining.key.primaryTitle, accented: false)
        } else {
            KeyCapButton.hideGlobalCallout()
        }
    }

    private func startBackspaceRepeat(for session: TouchSession) {
        guard !session.isSwipeLeftClearActive else { return }
        session.key.onRepeatTick?()
        session.repeatCount = 1
        session.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.068, repeats: true) { [weak session] timer in
            guard let session = session else {
                timer.invalidate()
                return
            }
            session.repeatCount += 1
            session.key.onRepeatTick?()
            if session.repeatCount == 10 {
                timer.invalidate()
                session.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.042, repeats: true) { [weak session] inner in
                    guard let session = session else {
                        inner.invalidate()
                        return
                    }
                    session.key.onRepeatTick?()
                }
            }
        }
    }

    private func enterTrackpadMode(for session: TouchSession) {
        guard !session.isTrackpadActive else { return }
        session.cancelTimers()
        session.isTrackpadActive = true
        session.key.setExternalVisualState(pressed: true, trackpad: true)
        KeyCapButton.triggerGlobalSelectionHaptic()
        session.key.onTrackpadStart?()
    }

    private func buildKeys() {
        row1Buttons = row1Specs.map { makeLetterButton(spec: $0) }
        row1Buttons.forEach { addSubview($0) }

        row2LeftDeadZone.backgroundColor = .clear
        row2RightDeadZone.backgroundColor = .clear
        row2LeftDeadZone.isUserInteractionEnabled = false
        row2RightDeadZone.isUserInteractionEnabled = false
        addSubview(row2LeftDeadZone)
        addSubview(row2RightDeadZone)

        row2Buttons = row2Specs.map { makeLetterButton(spec: $0) }
        row2Buttons.forEach { addSubview($0) }

        shiftButton.keyStyle = .function
        shiftButton.behavior = .shift
        shiftButton.showsPopup = false
        shiftButton.symbolIconPointSize = 17
        shiftButton.symbolIconName = "shift"
        shiftButton.onTap = { [weak self] in self?.onShiftTap?() }
        shiftButton.onDoubleTap = { [weak self] in self?.onShiftDoubleTap?() }
        addSubview(shiftButton)

        row3Buttons = row3Specs.map { makeLetterButton(spec: $0) }
        row3Buttons.forEach { addSubview($0) }

        backspaceButton.keyStyle = .function
        backspaceButton.behavior = .backspace
        backspaceButton.showsPopup = false
        backspaceButton.symbolIconPointSize = 18
        backspaceButton.symbolIconName = "delete.left"
        backspaceButton.onTap = { [weak self] in self?.onBackspaceTap?() }
        backspaceButton.onRepeatTick = { [weak self] in self?.onBackspaceRepeat?() }
        backspaceButton.onBackspaceSwipeStart = { [weak self] in self?.onBackspaceSwipeStart?() }
        backspaceButton.onBackspaceSwipeDelta = { [weak self] steps in self?.onBackspaceSwipeDelta?(steps) }
        backspaceButton.onBackspaceSwipeEnd = { [weak self] total in self?.onBackspaceSwipeEnd?(total) }
        addSubview(backspaceButton)

        // Row 4 strict order: 符、123、，、空格、中英、回车
        symbolButton.keyStyle = .function
        symbolButton.showsPopup = false
        symbolButton.primaryTitle = "符"
        symbolButton.primaryFont = .systemFont(ofSize: 16, weight: .regular)
        symbolButton.onTap = { [weak self] in self?.onSwitchToSymbols?() }
        addSubview(symbolButton)

        numpadButton.keyStyle = .function
        numpadButton.showsPopup = false
        numpadButton.primaryTitle = "123"
        numpadButton.primaryFont = .systemFont(ofSize: 15, weight: .regular)
        numpadButton.onTap = { [weak self] in self?.onSwitchToNumpad?() }
        addSubview(numpadButton)

        commaButton.keyStyle = .function
        commaButton.showsPopup = true
        commaButton.primaryTitle = "，"
        commaButton.topHintTitle = "。"
        commaButton.secondaryOutput = "。"
        commaButton.primaryFont = .systemFont(ofSize: 18, weight: .regular)
        commaButton.onTap = { [weak self] in self?.onCommaTap?() }
        commaButton.onSecondary = { [weak self] in self?.onCommaSecondaryPeriod?() }
        addSubview(commaButton)

        spaceButton.keyStyle = .regular
        spaceButton.behavior = .spaceTrackpad
        spaceButton.showsPopup = false
        spaceButton.symbolIconPointSize = 16
        spaceButton.symbolIconName = "space"
        spaceButton.onTap = { [weak self] in self?.onSpaceTap?() }
        spaceButton.onTrackpadStart = { [weak self] in self?.onSpaceTrackpadStart?() }
        spaceButton.onTrackpadMove = { [weak self] delta in self?.onSpaceTrackpadMove?(delta) }
        spaceButton.onTrackpadEnd = { [weak self] in self?.onSpaceTrackpadEnd?() }
        addSubview(spaceButton)

        langButton.keyStyle = .function
        langButton.showsPopup = false
        langButton.secondaryOutput = "🌐"
        langButton.primaryFont = .systemFont(ofSize: 14.5, weight: .medium)
        langButton.onTap = { [weak self] in self?.onToggleLanguage?() }
        langButton.onSecondary = { [weak self] in self?.onNextKeyboard?() }
        addSubview(langButton)

        returnButton.keyStyle = .function
        returnButton.showsPopup = false
        returnButton.primaryTitle = "换行"
        returnButton.primaryFont = .systemFont(ofSize: 15.5, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        addSubview(returnButton)

        allInteractiveButtons = row1Buttons + row2Buttons + row3Buttons + [
            shiftButton, backspaceButton,
            symbolButton, numpadButton, commaButton, spaceButton, langButton, returnButton
        ]
        // Unified multi-touch engine handles all touches on QwertyKeyboardView directly
        allInteractiveButtons.forEach { $0.isUserInteractionEnabled = false }
        updateLanguageAppearance(mode: .chinese, shiftState: .lowercase, isComposing: false)
    }

    private func makeLetterButton(spec: LetterSpec) -> KeyCapButton {
        let btn = KeyCapButton()
        btn.isLetterKey = true
        btn.keyStyle = .regular
        btn.showsPopup = true
        btn.primaryTitle = spec.letter.uppercased()
        btn.topHintTitle = spec.defaultSecondary
        btn.secondaryOutput = spec.defaultSecondary
        btn.primaryFont = .systemFont(ofSize: 21, weight: .regular)
        btn.onTap = { [weak self] in
            guard let self = self else { return }
            let output: String
            if self.currentLanguageMode == .english || self.currentShiftState != .lowercase {
                output = (self.currentShiftState == .lowercase) ? spec.letter : spec.letter.uppercased()
            } else {
                output = spec.letter
            }
            self.onLetterTap?(output)
        }
        return btn
    }

    public func refreshThemeColors() {
        backgroundColor = KeyboardTheme.touchCaptureClear
        for sub in subviews {
            if let btn = sub as? KeyCapButton {
                btn.refreshThemeColors()
            }
        }
        hasAppliedLanguageAppearance = false
        updateLanguageAppearance(
            mode: currentLanguageMode,
            shiftState: currentShiftState,
            isComposing: isComposingPinyin
        )
    }

    public func applyCustomConfig(_ config: KeyboardCustomConfig) {
        let cardOptionPresets: [String: [String]] = [
            "q": ["1", "①", "一"], "w": ["2", "②", "二"], "e": ["3", "③", "三"],
            "r": ["4", "④", "四"], "t": ["5", "⑤", "五"], "y": ["6", "⑥", "六"],
            "u": ["7", "⑦", "七"], "i": ["8", "⑧", "八"], "o": ["9", "⑨", "九"],
            "p": ["0", "⑩", "零"],
            "a": ["~", "～", "—"], "s": ["/", "\\", "、"], "d": [":", "："],
            "f": [";", "；"], "g": ["(", "（", "[", "【"], "h": [")", "）", "]", "】"],
            "j": ["@", "·", "•"], "k": ["“", "\"", "「", "《"], "l": ["”", "\"", "」", "》"],
            "z": ["-", "—", "·"], "x": ["_", "-", "×"], "c": ["#", "¥", "$"],
            "v": ["?", "？", "¿"], "b": ["!", "！", "¡"], "n": ["，", ",", "、"],
            "m": ["。", ".", "……"]
        ]

        func configureButton(_ btn: KeyCapButton, keyId: String, fallbackSecondary: String) {
            let profile = config.keyProfiles[keyId]
                ?? KeySwipeProfile(swipeUp: .text(fallbackSecondary), swipeDown: .none, longPress: .text(fallbackSecondary))

            let upLabel = profile.swipeUp.displayLabel
            btn.topHintTitle = config.showTopHints && !upLabel.isEmpty ? upLabel : nil
            btn.secondaryOutput = upLabel.isEmpty ? nil : upLabel
            btn.onSecondary = (profile.swipeUp == .none) ? nil : { [weak self] in
                self?.onCustomAction?(profile.swipeUp)
            }

            let downLabel = profile.swipeDown.displayLabel
            btn.bottomHintTitle = (config.enableSwipeDown && config.showBottomHints && !downLabel.isEmpty) ? downLabel : nil
            btn.swipeDownOutput = (config.enableSwipeDown && !downLabel.isEmpty) ? downLabel : nil
            btn.onSwipeDown = (config.enableSwipeDown && profile.swipeDown != .none) ? { [weak self] in
                self?.onCustomAction?(profile.swipeDown)
            } : nil

            let lpLabel = profile.longPress.displayLabel
            btn.longPressOutput = lpLabel.isEmpty ? nil : lpLabel
            if case .text(let t) = profile.longPress {
                var opts = cardOptionPresets[keyId] ?? [t]
                if opts.first != t {
                    opts.removeAll { $0 == t }
                    opts.insert(t, at: 0)
                }
                btn.longPressCardOptions = opts
                btn.onLongPressSelectOption = { [weak self] chosen in
                    self?.onCustomAction?(.text(chosen))
                }
            } else {
                btn.longPressCardOptions = lpLabel.isEmpty ? [] : [lpLabel]
                btn.onLongPressSelectOption = nil
            }
            btn.onLongPress = (profile.longPress == .none) ? nil : { [weak self] in
                self?.onCustomAction?(profile.longPress)
            }
        }

        for (btn, spec) in zip(row1Buttons, row1Specs) {
            configureButton(btn, keyId: spec.letter, fallbackSecondary: spec.defaultSecondary)
        }
        for (btn, spec) in zip(row2Buttons, row2Specs) {
            configureButton(btn, keyId: spec.letter, fallbackSecondary: spec.defaultSecondary)
        }
        for (btn, spec) in zip(row3Buttons, row3Specs) {
            configureButton(btn, keyId: spec.letter, fallbackSecondary: spec.defaultSecondary)
        }

        if let commaProfile = config.keyProfiles["comma"] {
            let downLabel = commaProfile.swipeDown.displayLabel
            commaButton.swipeDownOutput = (config.enableSwipeDown && !downLabel.isEmpty) ? downLabel : nil
            commaButton.onSwipeDown = (config.enableSwipeDown && commaProfile.swipeDown != .none) ? { [weak self] in
                self?.onCustomAction?(commaProfile.swipeDown)
            } : nil
        }
    }

    public func updateLanguageAppearance(mode: InputLanguageMode, shiftState: ShiftState, isComposing: Bool) {
        if hasAppliedLanguageAppearance
            && currentLanguageMode == mode
            && currentShiftState == shiftState
            && isComposingPinyin == isComposing {
            return
        }
        hasAppliedLanguageAppearance = true
        currentLanguageMode = mode
        currentShiftState = shiftState
        isComposingPinyin = isComposing

        let showUpper = (mode == .chinese) || (shiftState != .lowercase)
        for (btn, spec) in zip(row1Buttons, row1Specs) {
            btn.primaryTitle = showUpper ? spec.letter.uppercased() : spec.letter
        }
        for (btn, spec) in zip(row2Buttons, row2Specs) {
            btn.primaryTitle = showUpper ? spec.letter.uppercased() : spec.letter
        }
        for (btn, spec) in zip(row3Buttons, row3Specs) {
            btn.primaryTitle = showUpper ? spec.letter.uppercased() : spec.letter
        }

        if mode == .chinese && isComposing {
            shiftButton.symbolIconName = nil
            shiftButton.primaryTitle = "分词"
            shiftButton.primaryFont = .systemFont(ofSize: 13.5, weight: .regular)
            shiftButton.isToggledOn = false
        } else {
            switch shiftState {
            case .lowercase:
                shiftButton.symbolIconName = "shift"
                shiftButton.isToggledOn = false
            case .shifted:
                shiftButton.symbolIconName = "shift.fill"
                shiftButton.isToggledOn = true
            case .capsLocked:
                shiftButton.symbolIconName = "capslock.fill"
                shiftButton.isToggledOn = true
            }
        }

        if mode == .chinese {
            commaButton.primaryTitle = "，"
            commaButton.topHintTitle = "。"
            commaButton.secondaryOutput = "。"
            commaButton.longPressCardOptions = ["。", "？", "！", "、", "……"]
            commaButton.onLongPressSelectOption = { [weak self] chosen in
                self?.onCustomAction?(.text(chosen))
            }
        } else {
            commaButton.primaryTitle = ","
            commaButton.topHintTitle = "."
            commaButton.secondaryOutput = "."
            commaButton.longPressCardOptions = [".", "?", "!", ";", ":"]
            commaButton.onLongPressSelectOption = { [weak self] chosen in
                self?.onCustomAction?(.text(chosen))
            }
        }

        let attributed = NSMutableAttributedString()
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 15.5, weight: .medium),
            .foregroundColor: KeyboardTheme.primaryText
        ]
        let inactiveAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: KeyboardTheme.mutedText
        ]
        if mode == .chinese {
            attributed.append(NSAttributedString(string: "中", attributes: activeAttrs))
            attributed.append(NSAttributedString(string: "/英", attributes: inactiveAttrs))
        } else {
            attributed.append(NSAttributedString(string: "英", attributes: activeAttrs))
            attributed.append(NSAttributedString(string: "/中", attributes: inactiveAttrs))
        }
        langButton.primaryAttributedTitle = attributed
    }

    public func updateReturnKey(type: UIReturnKeyType) {
        let (title, useAccent) = Self.returnKeyPresentation(for: type)
        returnButton.primaryTitle = title
        returnButton.keyStyle = useAccent ? .accent : .function
    }

    public static func returnKeyPresentation(for type: UIReturnKeyType) -> (String, Bool) {
        switch type {
        case .search, .google, .yahoo:
            return ("搜索", true)
        case .send:
            return ("发送", true)
        case .go:
            return ("前往", true)
        case .done:
            return ("完成", true)
        case .next:
            return ("下一项", false)
        case .join:
            return ("加入", true)
        case .route:
            return ("路线", true)
        case .continue:
            return ("继续", true)
        default:
            return ("换行", false)
        }
    }

    // MARK: - Layout

    public override func layoutSubviews() {
        super.layoutSubviews()
        let totalW = bounds.width
        let totalH = bounds.height
        guard totalW > 0 && totalH > 0 else { return }

        let isLandscape = totalW > 520
        let sidePad: CGFloat = isLandscape ? 8 : 3.5
        let topPad: CGFloat = isLandscape ? 4 : 5
        let bottomPad: CGFloat = 3
        let hGap = KeyboardTheme.keyHorizontalGap
        let availableH = max(120, totalH - topPad - bottomPad)
        // Fuller, taller key caps [42..50pt] with tighter vertical gap [6..8.5pt] for generous hit targets!
        let desiredGap: CGFloat = isLandscape ? 5.0 : 7.0
        let rawRowH = floor((availableH - desiredGap * 3.0) / 4.0)
        let maxFittingRowH = floor((availableH - 5.0 * 3.0) / 4.0)
        let minRowH: CGFloat = isLandscape ? 30.0 : 42.0
        let rowH = min(maxFittingRowH, min(50.0, max(minRowH, rawRowH)))
        let vGap = max(5.0, min(8.5, floor((availableH - rowH * 4.0) / 3.0)))
        let blockH = rowH * 4.0 + vGap * 3.0
        let usableW = totalW - sidePad * 2

        // Row 1: 10 equal keys
        let r1Y = topPad + max(0, floor((availableH - blockH) * 0.5))
        let r1KeyW = (usableW - hGap * 9) / 10.0
        for (i, btn) in row1Buttons.enumerated() {
            let x = sidePad + CGFloat(i) * (r1KeyW + hGap)
            btn.frame = CGRect(x: x, y: r1Y, width: r1KeyW, height: rowH)
        }

        // Row 2: 9 keys with symmetric anti-mistouch margins
        let r2Y = r1Y + rowH + vGap
        let r2EdgeMargin = floor((r1KeyW + hGap) * 0.5)
        row2LeftDeadZone.frame = CGRect(x: 0, y: r2Y, width: sidePad + r2EdgeMargin, height: rowH)
        row2RightDeadZone.frame = CGRect(x: totalW - sidePad - r2EdgeMargin, y: r2Y, width: sidePad + r2EdgeMargin, height: rowH)

        let r2UsableW = usableW - r2EdgeMargin * 2
        let r2KeyW = (r2UsableW - hGap * 8) / 9.0
        for (i, btn) in row2Buttons.enumerated() {
            let x = sidePad + r2EdgeMargin + CGFloat(i) * (r2KeyW + hGap)
            btn.frame = CGRect(x: x, y: r2Y, width: r2KeyW, height: rowH)
        }

        // Row 3: Shift + 7 letters + Backspace
        let r3Y = r2Y + rowH + vGap
        let sideFuncW = floor(r1KeyW * 1.38)
        let midSpaceGap: CGFloat = 6.5
        shiftButton.frame = CGRect(x: sidePad, y: r3Y, width: sideFuncW, height: rowH)
        backspaceButton.frame = CGRect(x: totalW - sidePad - sideFuncW, y: r3Y, width: sideFuncW, height: rowH)

        let r3LettersStart = sidePad + sideFuncW + midSpaceGap
        let r3LettersTotalW = usableW - (sideFuncW + midSpaceGap) * 2
        let r3KeyW = (r3LettersTotalW - hGap * 6) / 7.0
        for (i, btn) in row3Buttons.enumerated() {
            let x = r3LettersStart + CGFloat(i) * (r3KeyW + hGap)
            btn.frame = CGRect(x: x, y: r3Y, width: r3KeyW, height: rowH)
        }

        // Row 4 (strict order): 符、123、，、空格、中英、回车
        let r4Y = r3Y + rowH + vGap
        let r4UsableW = usableW - hGap * 5
        let ratios: [CGFloat] = [0.115, 0.120, 0.105, 0.320, 0.140, 0.200]
        let r4Buttons = [symbolButton, numpadButton, commaButton, spaceButton, langButton, returnButton]
        var curX = sidePad
        for (idx, btn) in r4Buttons.enumerated() {
            let w = (idx == r4Buttons.count - 1) ? (totalW - sidePad - curX) : floor(r4UsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: r4Y, width: w, height: rowH)
            curX += w + hGap
        }
    }
}
