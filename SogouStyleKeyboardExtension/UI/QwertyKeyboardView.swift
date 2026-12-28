import UIKit

public enum ShiftState {
    case lowercase
    case shifted
    case capsLocked
}

/// Sogou iOS 26-Key layout in dark frosted glass style with Hamster-level per-key customization.
/// Row 1 (Q-P): default swipe-up / long-press -> 1 2 3 4 5 6 7 8 9 0 (plus customizable swipe-down)
/// Row 2 (A-L): default swipe-up / long-press -> ~ / : ; ( ) @ “ ” (with symmetric anti-mistouch side margins)
/// Row 3: Shift | Z(-) X(_) C(#) V(?) B(!) N(，) M(。) | Backspace (swipe-left clear, long-press repeat)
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

    public override init(frame: CGRect) {
        super.init(frame: frame)
        buildKeys()
        applyCustomConfig(CustomConfigStore.shared.config)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildKeys()
        applyCustomConfig(CustomConfigStore.shared.config)
    }

    /// Finds the KeyCapButton at a given point (used by transparent overlay handwriting tap passthrough).
    public func keyButton(at point: CGPoint) -> KeyCapButton? {
        for subview in subviews.reversed() {
            if let btn = subview as? KeyCapButton, btn.frame.contains(point), !btn.isHidden {
                return btn
            }
        }
        return nil
    }

    private func buildKeys() {
        row1Buttons = row1Specs.map { makeLetterButton(spec: $0) }
        row1Buttons.forEach { addSubview($0) }

        row2LeftDeadZone.backgroundColor = .clear
        row2RightDeadZone.backgroundColor = .clear
        row2LeftDeadZone.isUserInteractionEnabled = true
        row2RightDeadZone.isUserInteractionEnabled = true
        addSubview(row2LeftDeadZone)
        addSubview(row2RightDeadZone)

        row2Buttons = row2Specs.map { makeLetterButton(spec: $0) }
        row2Buttons.forEach { addSubview($0) }

        shiftButton.keyStyle = .function
        shiftButton.behavior = .shift
        shiftButton.showsPopup = false
        shiftButton.primaryTitle = "⇧"
        shiftButton.primaryFont = .systemFont(ofSize: 18, weight: .medium)
        shiftButton.onTap = { [weak self] in self?.onShiftTap?() }
        shiftButton.onDoubleTap = { [weak self] in self?.onShiftDoubleTap?() }
        addSubview(shiftButton)

        row3Buttons = row3Specs.map { makeLetterButton(spec: $0) }
        row3Buttons.forEach { addSubview($0) }

        backspaceButton.keyStyle = .function
        backspaceButton.behavior = .backspace
        backspaceButton.showsPopup = false
        backspaceButton.primaryTitle = "⌫"
        backspaceButton.primaryFont = .systemFont(ofSize: 18, weight: .medium)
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
        symbolButton.primaryFont = .systemFont(ofSize: 15.5, weight: .medium)
        symbolButton.onTap = { [weak self] in self?.onSwitchToSymbols?() }
        addSubview(symbolButton)

        numpadButton.keyStyle = .function
        numpadButton.showsPopup = false
        numpadButton.primaryTitle = "123"
        numpadButton.primaryFont = .systemFont(ofSize: 14.5, weight: .medium)
        numpadButton.onTap = { [weak self] in self?.onSwitchToNumpad?() }
        addSubview(numpadButton)

        commaButton.keyStyle = .regular
        commaButton.showsPopup = true
        commaButton.primaryTitle = "，"
        commaButton.topHintTitle = "。"
        commaButton.secondaryOutput = "。"
        commaButton.primaryFont = .systemFont(ofSize: 18, weight: .medium)
        commaButton.onTap = { [weak self] in self?.onCommaTap?() }
        commaButton.onSecondary = { [weak self] in self?.onCommaSecondaryPeriod?() }
        addSubview(commaButton)

        spaceButton.keyStyle = .regular
        spaceButton.behavior = .spaceTrackpad
        spaceButton.showsPopup = false
        spaceButton.primaryTitle = "空格"
        spaceButton.primaryFont = .systemFont(ofSize: 14.5, weight: .regular)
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
        returnButton.primaryFont = .systemFont(ofSize: 15, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        addSubview(returnButton)

        updateLanguageAppearance(mode: .chinese, shiftState: .lowercase, isComposing: false)
    }

    private func makeLetterButton(spec: LetterSpec) -> KeyCapButton {
        let btn = KeyCapButton()
        btn.keyStyle = .regular
        btn.showsPopup = true
        btn.primaryTitle = spec.letter.uppercased()
        btn.topHintTitle = spec.defaultSecondary
        btn.secondaryOutput = spec.defaultSecondary
        btn.primaryFont = .systemFont(ofSize: 19.5, weight: .regular)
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

    public func applyCustomConfig(_ config: KeyboardCustomConfig) {
        let allPairs = zip(row1Buttons, row1Specs)
        let r2Pairs = zip(row2Buttons, row2Specs)
        let r3Pairs = zip(row3Buttons, row3Specs)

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
            btn.onLongPress = (profile.longPress == .none) ? nil : { [weak self] in
                self?.onCustomAction?(profile.longPress)
            }
        }

        for (btn, spec) in allPairs {
            configureButton(btn, keyId: spec.letter, fallbackSecondary: spec.defaultSecondary)
        }
        for (btn, spec) in r2Pairs {
            configureButton(btn, keyId: spec.letter, fallbackSecondary: spec.defaultSecondary)
        }
        for (btn, spec) in r3Pairs {
            configureButton(btn, keyId: spec.letter, fallbackSecondary: spec.defaultSecondary)
        }

        // Comma custom swipe-down support
        if let commaProfile = config.keyProfiles["comma"] {
            let downLabel = commaProfile.swipeDown.displayLabel
            commaButton.swipeDownOutput = (config.enableSwipeDown && !downLabel.isEmpty) ? downLabel : nil
            commaButton.onSwipeDown = (config.enableSwipeDown && commaProfile.swipeDown != .none) ? { [weak self] in
                self?.onCustomAction?(commaProfile.swipeDown)
            } : nil
        }
    }

    public func updateLanguageAppearance(mode: InputLanguageMode, shiftState: ShiftState, isComposing: Bool) {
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
            shiftButton.primaryTitle = "分词"
            shiftButton.primaryFont = .systemFont(ofSize: 13.5, weight: .medium)
            shiftButton.isToggledOn = false
        } else {
            shiftButton.primaryFont = .systemFont(ofSize: 18, weight: .medium)
            switch shiftState {
            case .lowercase:
                shiftButton.primaryTitle = "⇧"
                shiftButton.isToggledOn = false
            case .shifted:
                shiftButton.primaryTitle = "⬆"
                shiftButton.isToggledOn = true
            case .capsLocked:
                shiftButton.primaryTitle = "⇪"
                shiftButton.isToggledOn = true
            }
        }

        if mode == .chinese {
            commaButton.primaryTitle = "，"
            commaButton.topHintTitle = "。"
            commaButton.secondaryOutput = "。"
        } else {
            commaButton.primaryTitle = ","
            commaButton.topHintTitle = "."
            commaButton.secondaryOutput = "."
        }

        spaceButton.primaryTitle = (mode == .chinese) ? "空格" : "space"

        let attributed = NSMutableAttributedString()
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 15, weight: .semibold),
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

        let sidePad: CGFloat = 4
        let topPad: CGFloat = 6
        let bottomPad: CGFloat = 5
        let hGap = KeyboardTheme.keyHorizontalGap
        let vGap = KeyboardTheme.keyVerticalGap

        let rowH = floor((totalH - topPad - bottomPad - vGap * 3) / 4.0)
        let usableW = totalW - sidePad * 2

        // Row 1: 10 equal keys
        let r1Y = topPad
        let r1KeyW = (usableW - hGap * 9) / 10.0
        for (i, btn) in row1Buttons.enumerated() {
            let x = sidePad + CGFloat(i) * (r1KeyW + hGap)
            btn.frame = CGRect(x: x, y: r1Y, width: r1KeyW, height: rowH)
        }

        // Row 2: 9 keys with symmetric anti-mistouch side margins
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
        let midSpaceGap: CGFloat = 6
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
        let ratios: [CGFloat] = [0.115, 0.125, 0.110, 0.310, 0.145, 0.195]
        let r4Buttons = [symbolButton, numpadButton, commaButton, spaceButton, langButton, returnButton]
        var curX = sidePad
        for (idx, btn) in r4Buttons.enumerated() {
            let w = (idx == r4Buttons.count - 1) ? (totalW - sidePad - curX) : floor(r4UsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: r4Y, width: w, height: rowH)
            curX += w + hGap
        }
    }
}
