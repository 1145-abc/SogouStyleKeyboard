import UIKit

/// Smooth calligraphic handwriting canvas supporting both:
/// 1. Dedicated handwriting panel (with subtle frosted 米字格 guide lines)
/// 2. Sogou-style transparent keyboard overlay mode (taps pass through to keys; drags draw ink)
public final class HandwritingCanvasView: UIView {

    public var isTransparentOverlayMode: Bool = false {
        didSet {
            refreshThemeColors()
            hintLabel.isHidden = isTransparentOverlayMode || !strokes.isEmpty
        }
    }

    /// Invoked in overlay mode when user performs a short tap without drawing strokes.
    public var onPassthroughTap: ((CGPoint) -> Void)?
    /// Invoked whenever strokes are ready for recognition.
    public var onRequestRecognize: (([[CGPoint]]) -> Void)?
    public var onStrokesChanged: ((Bool) -> Void)?

    public var hasInk: Bool {
        !strokes.isEmpty || !activeStroke.isEmpty
    }

    private var strokes: [[CGPoint]] = []
    private var activeStroke: [CGPoint] = []
    private var touchStartPoint: CGPoint = .zero
    private var maxDragDistance: CGFloat = 0
    private var didCaptureAsInk: Bool = false

    private var recognizeDebounceTimer: Timer?
    private let hintLabel = UILabel()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    deinit {
        recognizeDebounceTimer?.invalidate()
    }

    private func setupView() {
        isMultipleTouchEnabled = false
        backgroundColor = UIColor(white: 1.0, alpha: 0.05)
        layer.cornerRadius = 10
        layer.borderWidth = 0.6
        layer.borderColor = UIColor(white: 1.0, alpha: 0.14).cgColor
        clipsToBounds = true

        hintLabel.text = "在此手写（支持单字 / 连写，停顿自动识别）"
        hintLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        hintLabel.textAlignment = .center
        hintLabel.isUserInteractionEnabled = false
        addSubview(hintLabel)
        refreshThemeColors()
    }

    public func refreshThemeColors() {
        let isDark = KeyboardTheme.effectiveIsDark
        if isTransparentOverlayMode {
            backgroundColor = .clear
            layer.borderWidth = 0
        } else {
            backgroundColor = isDark ? UIColor(white: 1.0, alpha: 0.05) : UIColor(white: 1.0, alpha: 0.50)
            layer.borderWidth = 0.6
            layer.borderColor = (isDark ? UIColor(white: 1.0, alpha: 0.14) : UIColor(white: 0.0, alpha: 0.12)).cgColor
        }
        hintLabel.textColor = KeyboardTheme.mutedText.withAlphaComponent(0.65)
        setNeedsDisplay()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        hintLabel.frame = bounds.insetBy(dx: 12, dy: 8)
    }

    public func clearCanvas() {
        recognizeDebounceTimer?.invalidate()
        recognizeDebounceTimer = nil
        strokes.removeAll()
        activeStroke.removeAll()
        didCaptureAsInk = false
        hintLabel.isHidden = isTransparentOverlayMode
        onStrokesChanged?(false)
        setNeedsDisplay()
    }

    public func undoLastStroke() {
        recognizeDebounceTimer?.invalidate()
        guard !strokes.isEmpty else { return }
        strokes.removeLast()
        hintLabel.isHidden = isTransparentOverlayMode || !strokes.isEmpty
        onStrokesChanged?(!strokes.isEmpty)
        setNeedsDisplay()
        if strokes.isEmpty {
            onRequestRecognize?([])
        } else {
            scheduleRecognition(delay: 0.18)
        }
    }

    // MARK: - Touch Drawing

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        recognizeDebounceTimer?.invalidate()
        let pt = touch.location(in: self)
        touchStartPoint = pt
        maxDragDistance = 0

        if !isTransparentOverlayMode || !strokes.isEmpty {
            didCaptureAsInk = true
            activeStroke = [pt]
            hintLabel.isHidden = true
            setNeedsDisplay()
        } else {
            didCaptureAsInk = false
            activeStroke = [pt]
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)
        let dist = hypot(pt.x - touchStartPoint.x, pt.y - touchStartPoint.y)
        if dist > maxDragDistance { maxDragDistance = dist }

        if isTransparentOverlayMode && !didCaptureAsInk && maxDragDistance >= 11 {
            didCaptureAsInk = true
        }

        if didCaptureAsInk {
            activeStroke.append(pt)
            setNeedsDisplay()
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)

        if isTransparentOverlayMode && !didCaptureAsInk && strokes.isEmpty && maxDragDistance < 11 {
            activeStroke.removeAll()
            onPassthroughTap?(pt)
            return
        }

        if !activeStroke.isEmpty {
            activeStroke.append(pt)
            strokes.append(activeStroke)
            activeStroke.removeAll()
            hintLabel.isHidden = true
            onStrokesChanged?(true)
            setNeedsDisplay()

            let delay = max(0.20, min(1.0, CustomConfigStore.shared.config.handwritingAutoDelay))
            scheduleRecognition(delay: delay)
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeStroke.removeAll()
        setNeedsDisplay()
    }

    private func scheduleRecognition(delay: TimeInterval) {
        recognizeDebounceTimer?.invalidate()
        recognizeDebounceTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self = self, !self.strokes.isEmpty else { return }
            self.onRequestRecognize?(self.strokes)
        }
    }

    // MARK: - Rendering

    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        // Draw subtle 米字格 reference lines in dedicated panel mode
        if !isTransparentOverlayMode {
            drawGuideGrid(in: ctx, rect: rect)
        }

        // Draw crisp high-contrast ink strokes (bold haloed stroke in overlay mode, crisp white in panel)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let isDark = KeyboardTheme.effectiveIsDark
        if isTransparentOverlayMode {
            // Contrasting outer halo so strokes pop cleanly over either White Glass or Gray Glass keys
            let haloColor = isDark
                ? UIColor.black.withAlphaComponent(0.65)
                : UIColor.white.withAlphaComponent(0.82)
            ctx.setStrokeColor(haloColor.cgColor)
            ctx.setFillColor(haloColor.cgColor)
            ctx.setLineWidth(8.5)
            for stroke in strokes { drawSmoothStroke(stroke, in: ctx) }
            if didCaptureAsInk && !activeStroke.isEmpty { drawSmoothStroke(activeStroke, in: ctx) }
        }

        let inkColor = isDark
            ? UIColor(white: 0.98, alpha: 0.96)
            : UIColor(white: 0.08, alpha: 0.95)
        ctx.setStrokeColor(inkColor.cgColor)
        ctx.setFillColor(inkColor.cgColor)
        ctx.setLineWidth(isTransparentOverlayMode ? 5.2 : 5.5)

        for stroke in strokes {
            drawSmoothStroke(stroke, in: ctx)
        }
        if didCaptureAsInk && !activeStroke.isEmpty {
            drawSmoothStroke(activeStroke, in: ctx)
        }
        ctx.restoreGState()
    }

    private func drawGuideGrid(in ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        let gridColor = KeyboardTheme.effectiveIsDark
            ? UIColor(white: 1.0, alpha: 0.09)
            : UIColor(white: 0.0, alpha: 0.10)
        ctx.setStrokeColor(gridColor.cgColor)
        ctx.setLineWidth(0.8)
        ctx.setLineDash(phase: 0, lengths: [4, 4])

        // Horizontal & vertical center lines
        ctx.move(to: CGPoint(x: 12, y: rect.midY))
        ctx.addLine(to: CGPoint(x: rect.width - 12, y: rect.midY))
        ctx.move(to: CGPoint(x: rect.midX, y: 10))
        ctx.addLine(to: CGPoint(x: rect.midX, y: rect.height - 10))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawSmoothStroke(_ points: [CGPoint], in ctx: CGContext) {
        guard let first = points.first else { return }
        if points.count == 1 {
            ctx.fillEllipse(in: CGRect(x: first.x - 2.5, y: first.y - 2.5, width: 5, height: 5))
            return
        }
        ctx.beginPath()
        ctx.move(to: first)
        if points.count == 2 {
            ctx.addLine(to: points[1])
        } else {
            for i in 1..<(points.count - 1) {
                let mid = CGPoint(
                    x: (points[i].x + points[i + 1].x) * 0.5,
                    y: (points[i].y + points[i + 1].y) * 0.5
                )
                ctx.addQuadCurve(to: mid, control: points[i])
            }
            if let last = points.last {
                ctx.addLine(to: last)
            }
        }
        ctx.strokePath()
    }
}
