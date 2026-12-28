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

    private var currentShiftState: ShiftState = .lowercase
    private var currentLanguageMode: InputLanguageMode = .chinese
    private var isComposingPinyin: Bool = false
    private var hasAppliedLanguageAppearance: Bool = false
    private var allInteractiveButtons: [KeyCapButton] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        buildKeys()
        applyCustomConfig(CustomConfigStore.shared.config)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        isMultipleTouchEnabled = true
        buildKeys()
        applyCustomConfig(CustomConfigStore.shared.config)
    }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else {
            return nil
        }
        // 1. Direct hit on any key button
        for btn in allInteractiveButtons where !btn.isHidden && btn.frame.contains(point) {
            return btn
        }
        // 2. Preserve outer 8pt screen-edge anti-mistouch guard on Row 2
        if let firstR2 = row2Buttons.first,
           point.y >= firstR2.frame.minY && point.y <= firstR2.frame.maxY,
           (point.x < 8 || point.x > bounds.width - 8) {
            return nil
        }
        // 3. Snap gap touches (horizontal 5pt / vertical 10pt gaps) to nearest key -> ZERO dropped letters!
        var bestBtn: KeyCapButton?
        var bestDistSq: CGFloat = 22.0 * 22.0
        for btn in allInteractiveButtons where !btn.isHidden {
            let f = btn.frame
            let dx = max(0, max(f.minX - point.x, point.x - f.maxX))
            let dy = max(0, max(f.minY - point.y, point.y - f.maxY))
            let dSq = dx * dx + dy * dy
            if dSq < bestDistSq {
                bestDistSq = dSq
                bestBtn = btn
            }
        }
        return bestBtn ?? super.hitTest(point, with: event)
    }

    public func keyButton(at point: CGPoint) -> KeyCapButton? {
        return hitTest(point, with: nil) as? KeyCapButton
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
        updateLanguageAppearance(mode: .chinese, shiftState: .lowercase, isComposing: false)
    }

    private func makeLetterButton(spec: LetterSpec) -> KeyCapButton {
        let btn = KeyCapButton()
        btn.keyStyle = .regular
        btn.showsPopup = true
        btn.primaryTitle = spec.letter.uppercased()
        btn.topHintTitle = spec.defaultSecondary
        btn.secondaryOutput = spec.defaultSecondary
        btn.primaryFont = .systemFont(ofSize: 21, weight: .regular)
        btn.onTap = { [weak self] in
            guard let self = self else { return }
            let output: String
            if self.currentLanguageMode == .english {
                output = (self.currentShiftState == .lowercase) ? spec.letter : spec.letter.uppercased()
            } else {
                output = spec.letter
            }
            self.onLetterTap?(output)
        }
        return btn
    }

    public func refreshThemeColors() {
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
        let sidePad: CGFloat = isLandscape ? 8 : 4
        let topPad: CGFloat = isLandscape ? 4 : 6
        let bottomPad: CGFloat = 4
        let hGap = KeyboardTheme.keyHorizontalGap
        let availableH = max(120, totalH - topPad - bottomPad)
        // Lock key height into native ergonomic proportion [41..48pt] in portrait, never clipping Row 4
        let rawRowH = floor((availableH - 9.0 * 3.0) / 4.0)
        let maxFittingRowH = floor((availableH - 5.0 * 3.0) / 4.0)
        let minRowH: CGFloat = isLandscape ? 30.0 : 41.0
        let rowH = min(maxFittingRowH, min(48.0, max(minRowH, rawRowH)))
        let vGap = max(5.0, min(11.0, floor((availableH - rowH * 4.0) / 3.0)))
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
