import UIKit

/// Sogou-style integrated Handwriting Panel (独立手写面板).
/// Left: generous dark frosted writing canvas with 米字格 + bottom quick navigation bar.
/// Right: Backspace (or undo stroke), Clear, Comma/Period, Adaptive Return.
public final class HandwritingKeyboardView: UIView {

    public var onRecognizeStrokes: (([[CGPoint]]) -> Void)?
    public var onInsertText: ((String) -> Void)?
    public var onBackspaceTap: (() -> Void)?
    public var onBackspaceRepeat: (() -> Void)?
    public var onBackspaceSwipeStart: (() -> Void)?
    public var onBackspaceSwipeDelta: ((Int) -> Void)?
    public var onBackspaceSwipeEnd: ((Int) -> Void)?
    public var onSwitchToSymbols: (() -> Void)?
    public var onSwitchToNumpad: (() -> Void)?
    public var onReturnToQwerty: (() -> Void)?
    public var onSpaceTap: (() -> Void)?
    public var onReturnTap: (() -> Void)?

    public let canvasView = HandwritingCanvasView()

    // Right action column
    private let backspaceButton = KeyCapButton()
    private let clearButton = KeyCapButton()
    private let puncButton = KeyCapButton()
    private let returnButton = KeyCapButton()

    // Bottom navigation strip under canvas
    private let symbolButton = KeyCapButton()
    private let numpadButton = KeyCapButton()
    private let backQwertyButton = KeyCapButton()
    private let spaceButton = KeyCapButton()
    private let undoButton = KeyCapButton()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        buildView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildView()
    }

    private func buildView() {
        canvasView.isTransparentOverlayMode = false
        canvasView.onRequestRecognize = { [weak self] strokes in
            self?.onRecognizeStrokes?(strokes)
        }
        addSubview(canvasView)

        backspaceButton.keyStyle = .function
        backspaceButton.behavior = .backspace
        backspaceButton.showsPopup = false
        backspaceButton.symbolIconPointSize = 18
        backspaceButton.symbolIconName = "delete.left"
        backspaceButton.onTap = { [weak self] in
            guard let self = self else { return }
            if self.canvasView.hasInk {
                self.canvasView.undoLastStroke()
            } else {
                self.onBackspaceTap?()
            }
        }
        backspaceButton.onRepeatTick = { [weak self] in
            guard let self = self else { return }
            if self.canvasView.hasInk {
                self.canvasView.clearCanvas()
            } else {
                self.onBackspaceRepeat?()
            }
        }
        backspaceButton.onBackspaceSwipeStart = { [weak self] in
            guard let self = self else { return }
            if self.canvasView.hasInk {
                self.canvasView.clearCanvas()
                self.onRecognizeStrokes?([])
            } else {
                self.onBackspaceSwipeStart?()
            }
        }
        backspaceButton.onBackspaceSwipeDelta = { [weak self] steps in
            guard let self = self, !self.canvasView.hasInk else { return }
            self.onBackspaceSwipeDelta?(steps)
        }
        backspaceButton.onBackspaceSwipeEnd = { [weak self] total in
            guard let self = self, !self.canvasView.hasInk else { return }
            self.onBackspaceSwipeEnd?(total)
        }
        addSubview(backspaceButton)

        clearButton.keyStyle = .function
        clearButton.showsPopup = false
        clearButton.primaryTitle = "清屏"
        clearButton.primaryFont = .systemFont(ofSize: 14.5, weight: .medium)
        clearButton.onTap = { [weak self] in
            self?.canvasView.clearCanvas()
            self?.onRecognizeStrokes?([])
        }
        addSubview(clearButton)

        puncButton.keyStyle = .regular
        puncButton.showsPopup = true
        puncButton.primaryTitle = "，"
        puncButton.topHintTitle = "。"
        puncButton.secondaryOutput = "。"
        puncButton.primaryFont = .systemFont(ofSize: 18, weight: .medium)
        puncButton.onTap = { [weak self] in self?.onInsertText?("，") }
        puncButton.onSecondary = { [weak self] in self?.onInsertText?("。") }
        addSubview(puncButton)

        returnButton.keyStyle = .function
        returnButton.showsPopup = false
        returnButton.primaryTitle = "换行"
        returnButton.primaryFont = .systemFont(ofSize: 15, weight: .medium)
        returnButton.onTap = { [weak self] in self?.onReturnTap?() }
        addSubview(returnButton)

        // Bottom strip
        symbolButton.keyStyle = .function
        symbolButton.showsPopup = false
        symbolButton.primaryTitle = "符"
        symbolButton.primaryFont = .systemFont(ofSize: 14.5, weight: .medium)
        symbolButton.onTap = { [weak self] in self?.onSwitchToSymbols?() }
        addSubview(symbolButton)

        numpadButton.keyStyle = .function
        numpadButton.showsPopup = false
        numpadButton.primaryTitle = "123"
        numpadButton.primaryFont = .systemFont(ofSize: 14, weight: .medium)
        numpadButton.onTap = { [weak self] in self?.onSwitchToNumpad?() }
        addSubview(numpadButton)

        backQwertyButton.keyStyle = .accent
        backQwertyButton.showsPopup = false
        backQwertyButton.primaryTitle = "26键"
        backQwertyButton.primaryFont = .systemFont(ofSize: 14, weight: .semibold)
        backQwertyButton.onTap = { [weak self] in self?.onReturnToQwerty?() }
        addSubview(backQwertyButton)

        spaceButton.keyStyle = .regular
        spaceButton.showsPopup = false
        spaceButton.symbolIconPointSize = 16
        spaceButton.symbolIconName = "space"
        spaceButton.onTap = { [weak self] in self?.onSpaceTap?() }
        addSubview(spaceButton)

        undoButton.keyStyle = .function
        undoButton.showsPopup = false
        undoButton.primaryTitle = "撤销"
        undoButton.primaryFont = .systemFont(ofSize: 14, weight: .medium)
        undoButton.onTap = { [weak self] in self?.canvasView.undoLastStroke() }
        addSubview(undoButton)
    }

    public func refreshThemeColors() {
        canvasView.refreshThemeColors()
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
        let pad: CGFloat = 5
        let gap: CGFloat = 6
        let rightColW = floor((totalW - pad * 2 - gap) * 0.195)
        let leftAreaW = totalW - pad * 2 - gap - rightColW

        let availableH = max(120, totalH - pad * 2)
        let rawRowH = floor((availableH - gap * 3) / 4.0)
        let maxFittingRowH = floor((availableH - 5.0 * 3.0) / 4.0)
        let minRowH: CGFloat = isLandscape ? 30.0 : 41.0
        let rowH = min(maxFittingRowH, min(48.0, max(minRowH, rawRowH)))
        let vGap = max(5.0, min(11.0, floor((availableH - rowH * 4.0) / 3.0)))
        let blockH = rowH * 4.0 + vGap * 3.0
        let startY = pad + max(0, floor((availableH - blockH) * 0.5))

        // Right 4 stacked controls
        let rightX = totalW - pad - rightColW
        let rightButtons = [backspaceButton, clearButton, puncButton, returnButton]
        for (i, btn) in rightButtons.enumerated() {
            let y = startY + CGFloat(i) * (rowH + vGap)
            btn.frame = CGRect(x: rightX, y: y, width: rightColW, height: rowH)
        }

        // Left writing canvas spans upper 3 rows
        let canvasH = rowH * 3 + vGap * 2
        canvasView.frame = CGRect(x: pad, y: startY, width: leftAreaW, height: canvasH)

        // Left bottom navigation row (Row 4)
        let bottomY = startY + canvasH + vGap
        let bottomUsableW = leftAreaW - gap * 4
        let ratios: [CGFloat] = [0.16, 0.18, 0.22, 0.25, 0.19]
        let bottomButtons = [symbolButton, numpadButton, backQwertyButton, spaceButton, undoButton]
        var curX = pad
        for (idx, btn) in bottomButtons.enumerated() {
            let w = (idx == bottomButtons.count - 1) ? (pad + leftAreaW - curX) : floor(bottomUsableW * ratios[idx])
            btn.frame = CGRect(x: curX, y: bottomY, width: w, height: rowH)
            curX += w + gap
        }
    }
}
