import UIKit

/// Companion Number 9-Grid (数字九宫格) in dark frosted glass style.
/// Left column: % - + ×
/// Middle 3x3: 1 2 3 / 4 5 6 / 7 8 9
/// Right column: 退格 . @
/// Bottom row: 符 返回 0 空格 回车
public final class NumpadKeyboardView: UIView {

    public var onInsertText: ((String) -> Void)?
    public var onBackspaceTap: (() -> Void)?
    public var onBackspaceRepeat: (() -> Void)?
    public var onBackspaceSwipeStart: (() -> Void)?
    public var onBackspaceSwipeDelta: ((Int) -> Void)?
    public var onBackspaceSwipeEnd: ((Int) -> Void)?
    public var onSwitchToSymbols: (() -> Void)?
    public var onReturnToQwerty: (() -> Void)?
    public var onSpaceTap: (() -> Void)?
    public var onReturnTap: (() -> Void)?

    private let leftSymbols = ["%", "-", "+", "×"]
    private let digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9"]

    private var leftButtons: [KeyCapButton] = []
    private var digitButtons: [KeyCapButton] = []

    private let backspaceButton = KeyCapButton()
    private let dotButton = KeyCapButton()
    private let atButton = KeyCapButton()

    // Bottom row: 符 返回 0 空格 回车
    private let symbolButton = KeyCapButton()
    private let backButton = KeyCapButton()
    private let zeroButton = KeyCapButton()
    private let spaceButton = KeyCapButton()
    private let returnButton = KeyCapButton()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        buildKeys()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildKeys()
    }

    private func buildKeys() {
        leftButtons = leftSymbols.map { sym in
            let btn = KeyCapButton()
            btn.keyStyle = .function
            btn.showsPopup = false
            btn.primaryTitle = sym
            btn.primaryFont = .systemFont(ofSize: 18, weight: .medium)
            btn.onTap = { [weak self] in self?.onInsertText?(sym) }
            addSubview(btn)
            return btn
        }

        digitButtons = digits.map { digit in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = false
            btn.primaryTitle = digit
            btn.primaryFont = .systemFont(ofSize: 22, weight: .regular)
            btn.onTap = { [weak self] in self?.onInsertText?(digit) }
            addSubview(btn)
            return btn
        }

        backspaceButton.keyStyle = .function
        backspaceButton.behavior = .backspace
        backspaceButton.showsPopup = false
        backspaceButton.primaryTitle = "⌫"
        backspaceButton.primaryFont = .systemFont(ofSize: 19, weight: .medium)
        backspaceButton.onTap = { [weak self] in self?.onBackspaceTap?() }
        backspaceButton.onRepeatTick = { [weak self] in self?.onBackspaceRepeat?() }
        backspaceButton.onBackspaceSwipeStart = { [weak self] in self?.onBackspaceSwipeStart?() }
        backspaceButton.onBackspaceSwipeDelta = { [weak self] steps in self?.onBackspaceSwipeDelta?(steps) }
        backspaceButton.onBackspaceSwipeEnd = { [weak self] total in self?.onBackspaceSwipeEnd?(total) }
        addSubview(backspaceButton)

        dotButton.keyStyle = .function
        dotButton.showsPopup = false
        dotButton.primaryTitle = "."
        dotButton.primaryFont = .systemFont(ofSize: 22, weight: .medium)
        dotButton.onTap = { [weak self] in self?.onInsertText?(".") }
        addSubview(dotButton)

        atButton.keyStyle = .function
        atButton.showsPopup = false
        atButton.primaryTitle = "@"
        atButton.primaryFont = .systemFont(ofSize: 19, weight: .medium)
        atButton.onTap = { [weak self] in self?.onInsertText?("@") }
        addSubview(atButton)

        // Bottom row: 符 返回 0 空格 回车
        symbolButton.keyStyle = .function
        symbolButton.showsPopup = false
        symbolButton.primaryTitle = "符"
        symbolButton.primaryFont = .systemFont(ofSize: 15.5, weight: .medium)
        symbolButton.onTap = { [weak self] in self?.onSwitchToSymbols?() }
        addSubview(symbolButton)

        backButton.keyStyle = .function
        backButton.showsPopup = false
        backButton.primaryTitle = "返回"
        backButton.primaryFont = .systemFont(ofSize: 15, weight: .medium)
        backButton.onTap = { [weak self] in self?.onReturnToQwerty?() }
        addSubview(backButton)

        zeroButton.keyStyle = .regular
        zeroButton.showsPopup = false
        zeroButton.primaryTitle = "0"
        zeroButton.primaryFont = .systemFont(ofSize: 22, weight: .regular)
        zeroButton.onTap = { [weak self] in self?.onInsertText?("0") }
        addSubview(zeroButton)

        spaceButton.keyStyle = .regular
        spaceButton.showsPopup = false
        spaceButton.primaryTitle = "空格"
        spaceButton.primaryFont = .systemFont(ofSize: 15, weight: .regular)
        spaceButton.onTap = { [weak self] in self?.onSpaceTap?() }
        addSubview(spaceButton)

        returnButton.keyStyle = .function
        returnButton.showsPopup = false
        returnButton.primaryTitle = "换行"
        returnButton.primaryFont = .systemFont(ofSize: 15, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        addSubview(returnButton)
    }

    public func updateReturnKey(type: UIReturnKeyType) {
        let (title, useAccent) = QwertyKeyboardView.returnKeyPresentation(for: type)
        returnButton.primaryTitle = title
        returnButton.keyStyle = useAccent ? .accent : .function
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let totalW = bounds.width
        let totalH = bounds.height
        guard totalW > 0 && totalH > 0 else { return }

        let sidePad: CGFloat = 5
        let topPad: CGFloat = 6
        let bottomPad: CGFloat = 5
        let hGap: CGFloat = 5.5
        let vGap: CGFloat = 6.5

        let usableW = totalW - sidePad * 2
        let rowH = floor((totalH - topPad - bottomPad - vGap * 3) / 4.0)
        let upperH = rowH * 3 + vGap * 2

        let sideColW = floor((usableW - hGap * 4) * 0.175)
        let midTotalW = usableW - sideColW * 2 - hGap * 2
        let digitW = (midTotalW - hGap * 2) / 3.0

        // Left column: 4 equal-height buttons spanning upperH (% - + ×)
        let leftBtnH = (upperH - vGap * 3) / 4.0
        for (i, btn) in leftButtons.enumerated() {
            let y = topPad + CGFloat(i) * (leftBtnH + vGap)
            btn.frame = CGRect(x: sidePad, y: y, width: sideColW, height: leftBtnH)
        }

        // Middle 3x3 digits (1-9)
        let midStartX = sidePad + sideColW + hGap
        for (i, btn) in digitButtons.enumerated() {
            let row = i / 3
            let col = i % 3
            let x = midStartX + CGFloat(col) * (digitW + hGap)
            let y = topPad + CGFloat(row) * (rowH + vGap)
            btn.frame = CGRect(x: x, y: y, width: digitW, height: rowH)
        }

        // Right column: 3 buttons (退格 . @)
        let rightX = totalW - sidePad - sideColW
        let rightButtons = [backspaceButton, dotButton, atButton]
        for (i, btn) in rightButtons.enumerated() {
            let y = topPad + CGFloat(i) * (rowH + vGap)
            btn.frame = CGRect(x: rightX, y: y, width: sideColW, height: rowH)
        }

        // Bottom row: 符 返回 0 空格 回车
        let bottomY = topPad + upperH + vGap
        let bottomUsableW = usableW - hGap * 4
        let ratios: [CGFloat] = [0.175, 0.195, 0.235, 0.220, 0.175]
        let bottomButtons = [symbolButton, backButton, zeroButton, spaceButton, returnButton]
        var curX = sidePad
        for (idx, btn) in bottomButtons.enumerated() {
            let w = (idx == bottomButtons.count - 1) ? (totalW - sidePad - curX) : floor(bottomUsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: bottomY, width: w, height: rowH)
            curX += w + hGap
        }
    }
}
