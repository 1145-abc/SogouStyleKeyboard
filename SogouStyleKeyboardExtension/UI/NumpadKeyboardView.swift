import UIKit

/// Companion Number 9-Grid matching Sogou iOS dark frosted screenshot:
/// Left unified pill column: % - + × (with subtle hairline dividers)
/// Middle 3x3: 1 2 3 / 4 5 6 / 7 8 9
/// Right column: ⌫ . @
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

    private let leftColumnContainer = UIView()
    private var leftButtons: [KeyCapButton] = []
    private var leftDividers: [UIView] = []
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
        backgroundColor = KeyboardTheme.touchCaptureClear
        buildKeys()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = KeyboardTheme.touchCaptureClear
        buildKeys()
    }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, alpha > 0.01, bounds.contains(point) else {
            return nil
        }
        if let direct = super.hitTest(point, with: event), direct is KeyCapButton {
            return direct
        }
        // Snap gap touches on Numpad to nearest digit/function key
        var bestBtn: KeyCapButton?
        var bestDistSq: CGFloat = 24.0 * 24.0
        for sub in subviews {
            guard let btn = sub as? KeyCapButton, !btn.isHidden else { continue }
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

    private func buildKeys() {
        leftColumnContainer.backgroundColor = KeyboardTheme.keyFunctionFill
        leftColumnContainer.layer.cornerRadius = KeyboardTheme.keyCornerRadius
        leftColumnContainer.clipsToBounds = true
        addSubview(leftColumnContainer)

        leftButtons = leftSymbols.map { sym in
            let btn = KeyCapButton()
            btn.keyStyle = .borderless
            btn.showsPopup = false
            btn.primaryTitle = sym
            btn.primaryFont = .systemFont(ofSize: 18, weight: .regular)
            btn.onTap = { [weak self] in self?.onInsertText?(sym) }
            leftColumnContainer.addSubview(btn)
            return btn
        }
        for _ in 0..<(leftSymbols.count - 1) {
            let line = UIView()
            line.backgroundColor = KeyboardTheme.separatorColor
            leftColumnContainer.addSubview(line)
            leftDividers.append(line)
        }

        digitButtons = digits.map { digit in
            let btn = KeyCapButton()
            btn.keyStyle = .regular
            btn.showsPopup = false
            btn.primaryTitle = digit
            btn.primaryFont = .systemFont(ofSize: 23, weight: .regular)
            btn.onTap = { [weak self] in self?.onInsertText?(digit) }
            addSubview(btn)
            return btn
        }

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

        dotButton.keyStyle = .function
        dotButton.showsPopup = false
        dotButton.primaryTitle = "."
        dotButton.primaryFont = .systemFont(ofSize: 22, weight: .regular)
        dotButton.onTap = { [weak self] in self?.onInsertText?(".") }
        addSubview(dotButton)

        atButton.keyStyle = .function
        atButton.showsPopup = false
        atButton.primaryTitle = "@"
        atButton.primaryFont = .systemFont(ofSize: 19, weight: .regular)
        atButton.onTap = { [weak self] in self?.onInsertText?("@") }
        addSubview(atButton)

        symbolButton.keyStyle = .function
        symbolButton.showsPopup = false
        symbolButton.primaryTitle = "符"
        symbolButton.primaryFont = .systemFont(ofSize: 16, weight: .regular)
        symbolButton.onTap = { [weak self] in self?.onSwitchToSymbols?() }
        addSubview(symbolButton)

        backButton.keyStyle = .function
        backButton.showsPopup = false
        backButton.primaryTitle = "返回"
        backButton.primaryFont = .systemFont(ofSize: 15.5, weight: .regular)
        backButton.onTap = { [weak self] in self?.onReturnToQwerty?() }
        addSubview(backButton)

        zeroButton.keyStyle = .regular
        zeroButton.showsPopup = false
        zeroButton.primaryTitle = "0"
        zeroButton.primaryFont = .systemFont(ofSize: 23, weight: .regular)
        zeroButton.onTap = { [weak self] in self?.onInsertText?("0") }
        addSubview(zeroButton)

        spaceButton.keyStyle = .function
        spaceButton.showsPopup = false
        spaceButton.symbolIconPointSize = 16
        spaceButton.symbolIconName = "space"
        spaceButton.onTap = { [weak self] in self?.onSpaceTap?() }
        addSubview(spaceButton)

        returnButton.keyStyle = .function
        returnButton.showsPopup = false
        returnButton.primaryTitle = "换行"
        returnButton.primaryFont = .systemFont(ofSize: 15.5, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        addSubview(returnButton)
    }

    public func refreshThemeColors() {
        backgroundColor = KeyboardTheme.touchCaptureClear
        leftColumnContainer.backgroundColor = KeyboardTheme.keyFunctionFill
        for btn in leftButtons { btn.refreshThemeColors() }
        for line in leftDividers { line.backgroundColor = KeyboardTheme.separatorColor }
        for sub in subviews {
            if let btn = sub as? KeyCapButton { btn.refreshThemeColors() }
        }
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

        let isLandscape = totalW > 520
        let sidePad: CGFloat = isLandscape ? 8 : 5
        let topPad: CGFloat = isLandscape ? 4 : 5
        let bottomPad: CGFloat = 4
        let hGap: CGFloat = 6

        let usableW = totalW - sidePad * 2
        let availableH = max(120, totalH - topPad - bottomPad)
        let rawRowH = floor((availableH - 7.0 * 3.0) / 4.0)
        let maxFittingRowH = floor((availableH - 5.0 * 3.0) / 4.0)
        let minRowH: CGFloat = isLandscape ? 30.0 : 41.0
        let rowH = min(maxFittingRowH, min(48.0, max(minRowH, rawRowH)))
        let vGap = max(5.0, min(11.0, floor((availableH - rowH * 4.0) / 3.0)))
        let blockH = rowH * 4.0 + vGap * 3.0
        let startY = topPad + max(0, floor((availableH - blockH) * 0.5))
        let upperH = rowH * 3 + vGap * 2

        let sideColW = floor((usableW - hGap * 4) * 0.165)
        let midTotalW = usableW - sideColW * 2 - hGap * 2
        let digitW = (midTotalW - hGap * 2) / 3.0

        // Unified left pill column (% - + ×)
        leftColumnContainer.frame = CGRect(x: sidePad, y: startY, width: sideColW, height: upperH)
        let leftBtnH = upperH / CGFloat(leftButtons.count)
        for (i, btn) in leftButtons.enumerated() {
            btn.frame = CGRect(x: 0, y: CGFloat(i) * leftBtnH, width: sideColW, height: leftBtnH)
        }
        for (i, div) in leftDividers.enumerated() {
            div.frame = CGRect(x: 8, y: CGFloat(i + 1) * leftBtnH, width: sideColW - 16, height: 0.5)
        }

        // Middle 3x3 digits (1-9)
        let midStartX = sidePad + sideColW + hGap
        for (i, btn) in digitButtons.enumerated() {
            let row = i / 3
            let col = i % 3
            let x = midStartX + CGFloat(col) * (digitW + hGap)
            let y = startY + CGFloat(row) * (rowH + vGap)
            btn.frame = CGRect(x: x, y: y, width: digitW, height: rowH)
        }

        // Right column (退格 . @)
        let rightX = totalW - sidePad - sideColW
        let rightButtons = [backspaceButton, dotButton, atButton]
        for (i, btn) in rightButtons.enumerated() {
            let y = startY + CGFloat(i) * (rowH + vGap)
            btn.frame = CGRect(x: rightX, y: y, width: sideColW, height: rowH)
        }

        // Bottom row: 符 返回 0 空格 回车
        let bottomY = startY + upperH + vGap
        let bottomUsableW = usableW - hGap * 4
        let ratios: [CGFloat] = [0.165, 0.220, 0.225, 0.225, 0.165]
        let bottomButtons = [symbolButton, backButton, zeroButton, spaceButton, returnButton]
        var curX = sidePad
        for (idx, btn) in bottomButtons.enumerated() {
            let w = (idx == bottomButtons.count - 1) ? (totalW - sidePad - curX) : floor(bottomUsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: bottomY, width: w, height: rowH)
            curX += w + hGap
        }
    }
}
