import UIKit

public final class KeyboardViewController: UIInputViewController {

    private enum PanelMode {
        case qwerty
        case numpad
        case symbols
        case handwriting
    }

    private let engine = InputEngine()
    private let handwritingRecognizer = HandwritingRecognizer()

    private let rootContainer = UIView()
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let darkTintView = UIView()
    private let candidateBar = CandidateBarView()
    private let qwertyView = QwertyKeyboardView()
    private let overlayHandwritingCanvas = HandwritingCanvasView()
    private let numpadView = NumpadKeyboardView()
    private let symbolView = SymbolKeyboardView()
    private let handwritingView = HandwritingKeyboardView()
    private let drawerView = KeyboardDrawerView()
    private let expandedOverlay = ExpandedCandidatesOverlayView()

    private var heightConstraint: NSLayoutConstraint?
    private var panelMode: PanelMode = .qwerty
    private var shiftState: ShiftState = .lowercase
    private var isCandidatesExpanded: Bool = false
    private var isDrawerOpen: Bool = false
    private var isOverlayHandwritingEnabled: Bool = false
    private var activeHandwritingCandidates: [Candidate] = []
    private var swipeDeletedStack: [String] = []
    private var swipeClearedComposing: Bool = false

    public override func viewDidLoad() {
        super.viewDidLoad()
        setupHierarchy()
        wireCallbacks()
        reloadCustomization()
        applyPanelMode(.qwerty)
        refreshReturnKeyAppearance()

        let initialSnap = engine.refreshPredictions(documentContextBefore: textDocumentProxy.documentContextBeforeInput)
        applySnapshot(initialSnap)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        inputView?.allowsSelfSizing = true
        ClipboardHistoryStore.shared.captureSystemPasteboardIfNeeded(hasFullAccess: hasFullAccess)
        reloadCustomization()
        refreshReturnKeyAppearance()
        if !engine.isComposing && activeHandwritingCandidates.isEmpty {
            let snap = engine.refreshPredictions(documentContextBefore: textDocumentProxy.documentContextBeforeInput)
            applySnapshot(snap)
        }
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = rootContainer.bounds
        guard bounds.width > 0 && bounds.height > 0 else { return }

        blurView.frame = view.bounds
        darkTintView.frame = view.bounds

        let barH = KeyboardTheme.candidateBarHeight
        // Keep exact 4-row height consistent across WeChat, Spotlight, and all host apps (fixes squished keys!)
        let bodyH = max(196, bounds.height - barH)
        let bodyFrame = CGRect(x: 0, y: barH, width: bounds.width, height: bodyH)

        candidateBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barH)
        qwertyView.frame = bodyFrame
        overlayHandwritingCanvas.frame = bodyFrame
        numpadView.frame = bodyFrame
        handwritingView.frame = bodyFrame
        drawerView.frame = bodyFrame
        expandedOverlay.frame = bodyFrame
        symbolView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barH + bodyH)
    }

    public override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshReturnKeyAppearance()
        if !engine.isComposing && activeHandwritingCandidates.isEmpty {
            let snap = engine.refreshPredictions(documentContextBefore: textDocumentProxy.documentContextBeforeInput)
            applySnapshot(snap)
        }
    }

    // MARK: - Setup & Customization Reload

    private func setupHierarchy() {
        view.backgroundColor = .clear
        inputView?.allowsSelfSizing = true

        blurView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blurView)

        darkTintView.backgroundColor = KeyboardTheme.backgroundOverlay
        darkTintView.isUserInteractionEnabled = false
        view.addSubview(darkTintView)

        // Pin a dedicated rootContainer with explicit height constraint (Apple-recommended pattern
        // so WeChat & Spotlight never squish keyboard row aspect ratio!)
        rootContainer.translatesAutoresizingMaskIntoConstraints = false
        rootContainer.backgroundColor = .clear
        view.addSubview(rootContainer)

        let initialHeight = KeyboardTheme.candidateBarHeight + CustomConfigStore.shared.config.heightPreset.rowsHeight
        let hc = rootContainer.heightAnchor.constraint(equalToConstant: initialHeight)
        hc.priority = UILayoutPriority(999)
        heightConstraint = hc

        NSLayoutConstraint.activate([
            rootContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rootContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rootContainer.topAnchor.constraint(equalTo: view.topAnchor),
            rootContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hc
        ])

        rootContainer.addSubview(candidateBar)
        rootContainer.addSubview(qwertyView)

        overlayHandwritingCanvas.isTransparentOverlayMode = true
        overlayHandwritingCanvas.isHidden = true
        rootContainer.addSubview(overlayHandwritingCanvas)

        rootContainer.addSubview(numpadView)
        rootContainer.addSubview(handwritingView)
        rootContainer.addSubview(symbolView)

        drawerView.isHidden = true
        rootContainer.addSubview(drawerView)

        expandedOverlay.isHidden = true
        rootContainer.addSubview(expandedOverlay)
    }

    private func reloadCustomization() {
        CustomConfigStore.shared.reloadFromDisk()
        let cfg = CustomConfigStore.shared.config
        qwertyView.applyCustomConfig(cfg)
        qwertyView.refreshThemeColors()
        numpadView.refreshThemeColors()
        symbolView.refreshThemeColors()
        handwritingView.refreshThemeColors()
        candidateBar.applyThemeAndTypography()
        darkTintView.backgroundColor = KeyboardTheme.backgroundOverlay

        let targetHeight = KeyboardTheme.candidateBarHeight + cfg.heightPreset.rowsHeight
        if heightConstraint?.constant != targetHeight {
            heightConstraint?.constant = targetHeight
            view.setNeedsLayout()
        }
        drawerView.refreshState(
            isHandwritingPanel: panelMode == .handwriting,
            isOverlayEnabled: isOverlayHandwritingEnabled
        )
    }

    private func wireCallbacks() {
        // Candidate Bar (single left icon toggles Hamster-style drawer!)
        candidateBar.onSelectCandidate = { [weak self] candidate in
            self?.commitCandidate(candidate)
        }
        candidateBar.onToggleDrawer = { [weak self] in
            self?.toggleDrawer()
        }
        candidateBar.onToggleExpandCandidates = { [weak self] in
            self?.toggleExpandedCandidates()
        }
        candidateBar.onDismissKeyboard = { [weak self] in
            self?.dismissKeyboard()
        }

        // Hamster-style Integrated 2x4 Drawer
        drawerView.onAction = { [weak self] action in
            self?.handleDrawerAction(action)
        }
        drawerView.onInsertText = { [weak self] text in
            self?.handleDirectSymbolInsertion(text)
        }
        drawerView.onClose = { [weak self] in
            self?.setDrawerOpen(false)
        }

        // Expanded Candidate Grid
        expandedOverlay.onSelectCandidate = { [weak self] candidate in
            self?.commitCandidate(candidate)
        }
        expandedOverlay.onClose = { [weak self] in
            self?.setCandidatesExpanded(false)
        }

        // 26-Key QWERTY View
        qwertyView.onLetterTap = { [weak self] letter in
            self?.handleLetterInput(letter)
        }
        qwertyView.onCustomAction = { [weak self] action in
            self?.executeCustomAction(action)
        }
        qwertyView.onShiftTap = { [weak self] in
            self?.handleShiftTap()
        }
        qwertyView.onShiftDoubleTap = { [weak self] in
            self?.handleShiftDoubleTap()
        }
        qwertyView.onBackspaceTap = { [weak self] in
            self?.handleBackspaceTap()
        }
        qwertyView.onBackspaceRepeat = { [weak self] in
            self?.handleBackspaceTap()
        }
        qwertyView.onBackspaceSwipeStart = { [weak self] in
            self?.handleBackspaceSwipeStart()
        }
        qwertyView.onBackspaceSwipeDelta = { [weak self] steps in
            self?.handleBackspaceSwipeDelta(steps)
        }
        qwertyView.onBackspaceSwipeEnd = { [weak self] total in
            self?.handleBackspaceSwipeEnd(total)
        }
        qwertyView.onSwitchToSymbols = { [weak self] in
            self?.commitTopIfComposing()
            self?.applyPanelMode(.symbols)
        }
        qwertyView.onSwitchToNumpad = { [weak self] in
            self?.commitTopIfComposing()
            self?.applyPanelMode(.numpad)
        }
        qwertyView.onCommaTap = { [weak self] in
            guard let self = self else { return }
            let punc = (self.engine.languageMode == .chinese) ? "，" : ","
            self.handleDirectSymbolInsertion(punc)
        }
        qwertyView.onCommaSecondaryPeriod = { [weak self] in
            guard let self = self else { return }
            let punc = (self.engine.languageMode == .chinese) ? "。" : "."
            self.handleDirectSymbolInsertion(punc)
        }
        qwertyView.onSpaceTap = { [weak self] in
            self?.handleSpaceTap()
        }
        qwertyView.onSpaceTrackpadStart = { [weak self] in
            self?.candidateBar.showStatusMessage("左右拖动移动光标")
        }
        qwertyView.onSpaceTrackpadMove = { [weak self] offset in
            self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }
        qwertyView.onSpaceTrackpadEnd = { [weak self] in
            guard let self = self else { return }
            let snap = self.engine.isComposing
                ? self.engine.currentSnapshot()
                : self.engine.refreshPredictions(documentContextBefore: self.textDocumentProxy.documentContextBeforeInput)
            self.applySnapshot(snap)
        }
        qwertyView.onToggleLanguage = { [weak self] in
            self?.toggleLanguageMode()
        }
        qwertyView.onNextKeyboard = { [weak self] in
            self?.advanceToNextInputMode()
        }
        qwertyView.onReturnTap = { [weak self] in
            self?.handleReturnTap()
        }

        // Transparent Overlay Handwriting Canvas
        overlayHandwritingCanvas.onPassthroughTap = { [weak self] point in
            guard let self = self else { return }
            if let keyBtn = self.qwertyView.keyButton(at: point) {
                keyBtn.triggerProgrammaticTap()
            }
        }
        overlayHandwritingCanvas.onRequestRecognize = { [weak self] strokes in
            self?.handleHandwritingRecognition(strokes: strokes)
        }

        // Dedicated Handwriting Panel
        handwritingView.onRecognizeStrokes = { [weak self] strokes in
            self?.handleHandwritingRecognition(strokes: strokes)
        }
        handwritingView.onInsertText = { [weak self] text in
            self?.clearAllHandwritingState()
            self?.handleDirectSymbolInsertion(text)
        }
        handwritingView.onBackspaceTap = { [weak self] in
            self?.handleBackspaceTap()
        }
        handwritingView.onBackspaceRepeat = { [weak self] in
            self?.handleBackspaceTap()
        }
        handwritingView.onBackspaceSwipeStart = { [weak self] in
            self?.handleBackspaceSwipeStart()
        }
        handwritingView.onBackspaceSwipeDelta = { [weak self] steps in
            self?.handleBackspaceSwipeDelta(steps)
        }
        handwritingView.onBackspaceSwipeEnd = { [weak self] total in
            self?.handleBackspaceSwipeEnd(total)
        }
        handwritingView.onSwitchToSymbols = { [weak self] in
            self?.clearAllHandwritingState()
            self?.applyPanelMode(.symbols)
        }
        handwritingView.onSwitchToNumpad = { [weak self] in
            self?.clearAllHandwritingState()
            self?.applyPanelMode(.numpad)
        }
        handwritingView.onReturnToQwerty = { [weak self] in
            self?.clearAllHandwritingState()
            self?.applyPanelMode(.qwerty)
        }
        handwritingView.onSpaceTap = { [weak self] in
            self?.handleSpaceTap()
        }
        handwritingView.onReturnTap = { [weak self] in
            self?.handleReturnTap()
        }

        // Numpad View
        numpadView.onInsertText = { [weak self] text in
            self?.handleDirectSymbolInsertion(text)
        }
        numpadView.onBackspaceTap = { [weak self] in
            self?.handleBackspaceTap()
        }
        numpadView.onBackspaceRepeat = { [weak self] in
            self?.handleBackspaceTap()
        }
        numpadView.onBackspaceSwipeStart = { [weak self] in
            self?.handleBackspaceSwipeStart()
        }
        numpadView.onBackspaceSwipeDelta = { [weak self] steps in
            self?.handleBackspaceSwipeDelta(steps)
        }
        numpadView.onBackspaceSwipeEnd = { [weak self] total in
            self?.handleBackspaceSwipeEnd(total)
        }
        numpadView.onSwitchToSymbols = { [weak self] in
            self?.applyPanelMode(.symbols)
        }
        numpadView.onReturnToQwerty = { [weak self] in
            self?.applyPanelMode(.qwerty)
        }
        numpadView.onSpaceTap = { [weak self] in
            self?.handleSpaceTap()
        }
        numpadView.onReturnTap = { [weak self] in
            self?.handleReturnTap()
        }

        // Symbol View
        symbolView.onInsertSymbol = { [weak self] symbol in
            self?.handleDirectSymbolInsertion(symbol)
        }
        symbolView.onBackspaceTap = { [weak self] in
            self?.handleBackspaceTap()
        }
        symbolView.onBackspaceRepeat = { [weak self] in
            self?.handleBackspaceTap()
        }
        symbolView.onBackspaceSwipeStart = { [weak self] in
            self?.handleBackspaceSwipeStart()
        }
        symbolView.onBackspaceSwipeDelta = { [weak self] steps in
            self?.handleBackspaceSwipeDelta(steps)
        }
        symbolView.onBackspaceSwipeEnd = { [weak self] total in
            self?.handleBackspaceSwipeEnd(total)
        }
        symbolView.onSwitchToQwerty = { [weak self] in
            self?.symbolView.setMorePanelVisible(false)
            self?.applyPanelMode(.qwerty)
        }
        symbolView.onSwitchToNumpad = { [weak self] in
            self?.symbolView.setMorePanelVisible(false)
            self?.applyPanelMode(.numpad)
        }
        symbolView.onSpaceTap = { [weak self] in
            self?.handleSpaceTap()
        }
        symbolView.onReturnTap = { [weak self] in
            self?.handleReturnTap()
        }
    }

    // MARK: - Panel, Drawer & State Management

    private func applyPanelMode(_ mode: PanelMode) {
        panelMode = mode
        setCandidatesExpanded(false)
        setDrawerOpen(false)
        clearAllHandwritingState()

        candidateBar.isHidden = (mode == .symbols)
        qwertyView.isHidden = (mode != .qwerty)
        overlayHandwritingCanvas.isHidden = !(mode == .qwerty && isOverlayHandwritingEnabled)
        numpadView.isHidden = (mode != .numpad)
        handwritingView.isHidden = (mode != .handwriting)
        symbolView.isHidden = (mode != .symbols)

        drawerView.refreshState(
            isHandwritingPanel: mode == .handwriting,
            isOverlayEnabled: isOverlayHandwritingEnabled
        )
        candidateBar.setDrawerOpen(false, overlayActive: isOverlayHandwritingEnabled)
    }

    private func toggleDrawer() {
        setDrawerOpen(!isDrawerOpen)
    }

    private func setDrawerOpen(_ open: Bool) {
        isDrawerOpen = open
        if open {
            setCandidatesExpanded(false)
            drawerView.resetToGrid()
            drawerView.refreshState(
                isHandwritingPanel: panelMode == .handwriting,
                isOverlayEnabled: isOverlayHandwritingEnabled
            )
        }
        drawerView.isHidden = !open
        candidateBar.setDrawerOpen(open, overlayActive: isOverlayHandwritingEnabled)
    }

    private func handleDrawerAction(_ action: KeyboardDrawerView.DrawerAction) {
        switch action {
        case .cycleScheme:
            let next = KeyboardSettings.shared.cyclePinyinScheme()
            drawerView.refreshState(isHandwritingPanel: panelMode == .handwriting, isOverlayEnabled: isOverlayHandwritingEnabled)
            flashToast("拼音方案：\(next.displayName)")

        case .cycleColorTheme:
            let all = KeyboardColorScheme.allCases
            let cur = CustomConfigStore.shared.config.colorScheme
            let next = all[((all.firstIndex(of: cur) ?? 0) + 1) % all.count]
            CustomConfigStore.shared.update { $0.colorScheme = next }
            reloadCustomization()
            flashToast("配色已切换：\(next.displayName)")

        case .cycleCandidateFontSize:
            let sizes: [CGFloat] = [16.0, 19.0, 21.0, 23.0]
            let cur = CustomConfigStore.shared.config.candidateFontSize
            let nextIdx = (sizes.firstIndex(where: { abs($0 - cur) < 0.8 }) ?? 1) + 1
            let next = sizes[nextIdx % sizes.count]
            CustomConfigStore.shared.update { $0.candidateFontSize = next }
            reloadCustomization()
            flashToast("候选字体：\(Int(next)) pt")

        case .clipboardHistory:
            drawerView.showClipboardPanel(hasFullAccess: hasFullAccess)

        case .handwritingPanel:
            setDrawerOpen(false)
            if panelMode == .handwriting {
                applyPanelMode(.qwerty)
            } else {
                commitTopIfComposing()
                applyPanelMode(.handwriting)
            }

        case .overlayHandwriting:
            setDrawerOpen(false)
            if panelMode != .qwerty { applyPanelMode(.qwerty) }
            toggleOverlayHandwriting()

        case .presetPhrases:
            drawerView.showPresetPhrasesList()

        case .fuzzyPinyin:
            let next = !KeyboardSettings.shared.fuzzyPinyinEnabled
            KeyboardSettings.shared.fuzzyPinyinEnabled = next
            drawerView.refreshState(isHandwritingPanel: panelMode == .handwriting, isOverlayEnabled: isOverlayHandwritingEnabled)
            flashToast(next ? "已开启模糊音" : "已关闭模糊音")
        }
    }

    private func toggleOverlayHandwriting() {
        isOverlayHandwritingEnabled.toggle()
        overlayHandwritingCanvas.clearCanvas()
        activeHandwritingCandidates = []
        overlayHandwritingCanvas.isHidden = !(panelMode == .qwerty && isOverlayHandwritingEnabled)
        drawerView.refreshState(
            isHandwritingPanel: panelMode == .handwriting,
            isOverlayEnabled: isOverlayHandwritingEnabled
        )
        candidateBar.setDrawerOpen(isDrawerOpen, overlayActive: isOverlayHandwritingEnabled)
        flashToast(isOverlayHandwritingEnabled ? "键盘叠写已开启：点按打字 / 拖动即手写" : "键盘叠写已关闭")
    }

    private func flashToast(_ message: String) {
        candidateBar.showStatusMessage(message)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self, !self.engine.isComposing, self.activeHandwritingCandidates.isEmpty else { return }
            self.applySnapshot(self.engine.currentSnapshot())
        }
    }

    private func applySnapshot(_ snapshot: EngineSnapshot) {
        candidateBar.update(with: snapshot, languageMode: engine.languageMode)
        qwertyView.updateLanguageAppearance(
            mode: engine.languageMode,
            shiftState: shiftState,
            isComposing: engine.isComposing
        )
        if isCandidatesExpanded {
            if snapshot.candidates.isEmpty {
                setCandidatesExpanded(false)
            } else {
                expandedOverlay.setCandidates(snapshot.candidates)
            }
        }
    }

    private func refreshReturnKeyAppearance() {
        let returnType = textDocumentProxy.returnKeyType ?? .default
        qwertyView.updateReturnKey(type: returnType)
        numpadView.updateReturnKey(type: returnType)
        handwritingView.updateReturnKey(type: returnType)
        symbolView.updateReturnKey(type: returnType)
    }

    private func toggleExpandedCandidates() {
        setCandidatesExpanded(!isCandidatesExpanded)
    }

    private func setCandidatesExpanded(_ expanded: Bool) {
        isCandidatesExpanded = expanded
        if expanded { setDrawerOpen(false) }
        candidateBar.setExpanded(expanded)
        expandedOverlay.isHidden = !expanded
        if expanded {
            let list = activeHandwritingCandidates.isEmpty ? engine.currentCandidates : activeHandwritingCandidates
            expandedOverlay.setCandidates(list)
        }
    }

    // MARK: - Handwriting Recognition

    private func handleHandwritingRecognition(strokes: [[CGPoint]]) {
        if strokes.isEmpty {
            activeHandwritingCandidates = []
            let snap = engine.refreshPredictions(documentContextBefore: textDocumentProxy.documentContextBeforeInput)
            applySnapshot(snap)
            return
        }

        candidateBar.showStatusMessage("识别中…")
        let highAcc = CustomConfigStore.shared.config.handwritingHighAccuracy
        handwritingRecognizer.recognize(strokes: strokes, highAccuracy: highAcc) { [weak self] results in
            guard let self = self else { return }
            self.activeHandwritingCandidates = results
            if results.isEmpty {
                self.candidateBar.updateWithHandwritingCandidates([], statusHint: "未识别，请继续书写")
            } else {
                self.candidateBar.updateWithHandwritingCandidates(results, statusHint: "手写候选")
            }
            if self.isCandidatesExpanded {
                self.expandedOverlay.setCandidates(results)
            }
        }
    }

    private func clearAllHandwritingState() {
        handwritingRecognizer.cancelPending()
        activeHandwritingCandidates = []
        handwritingView.canvasView.clearCanvas()
        overlayHandwritingCanvas.clearCanvas()
    }

    // MARK: - Hamster-Style Custom Actions

    private func executeCustomAction(_ action: KeyCustomAction) {
        switch action {
        case .text(let s):
            handleDirectSymbolInsertion(s)
        case .clearComposing:
            handleBackspaceSwipeStart()
            handleBackspaceSwipeEnd(1)
        case .moveCursorLeft:
            textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
        case .moveCursorRight:
            textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
        case .deleteWord:
            if engine.isComposing {
                handleBackspaceSwipeStart()
                handleBackspaceSwipeEnd(1)
            } else {
                deleteQuickWordChunk()
                let snap = engine.refreshPredictions(documentContextBefore: textDocumentProxy.documentContextBeforeInput)
                applySnapshot(snap)
            }
        case .switchHandwriting:
            commitTopIfComposing()
            applyPanelMode(panelMode == .handwriting ? .qwerty : .handwriting)
        case .toggleOverlayHandwriting:
            if panelMode != .qwerty { applyPanelMode(.qwerty) }
            toggleOverlayHandwriting()
        case .switchSymbols:
            commitTopIfComposing()
            applyPanelMode(.symbols)
        case .switchNumpad:
            commitTopIfComposing()
            applyPanelMode(.numpad)
        case .cyclePinyinScheme:
            let next = KeyboardSettings.shared.cyclePinyinScheme()
            flashToast("拼音方案：\(next.displayName)")
        case .toggleLanguage:
            toggleLanguageMode()
        case .dismissKeyboard:
            dismissKeyboard()
        case .none:
            break
        }
    }

    // MARK: - Input Actions

    private func handleLetterInput(_ letter: String) {
        if isDrawerOpen { setDrawerOpen(false) }
        if !activeHandwritingCandidates.isEmpty {
            clearAllHandwritingState()
        }
        let snap = engine.appendCharacter(letter)
        if engine.languageMode == .english && shiftState == .shifted {
            shiftState = .lowercase
        }
        applySnapshot(snap)
    }

    private func handleShiftTap() {
        if engine.languageMode == .chinese && engine.isComposing {
            let snap = engine.appendPinyinSeparator()
            applySnapshot(snap)
            return
        }

        switch shiftState {
        case .lowercase:
            shiftState = .shifted
        case .shifted, .capsLocked:
            shiftState = .lowercase
        }
        qwertyView.updateLanguageAppearance(
            mode: engine.languageMode,
            shiftState: shiftState,
            isComposing: engine.isComposing
        )
    }

    private func handleShiftDoubleTap() {
        if engine.languageMode == .chinese && engine.isComposing {
            return
        }
        shiftState = (shiftState == .capsLocked) ? .lowercase : .capsLocked
        qwertyView.updateLanguageAppearance(
            mode: engine.languageMode,
            shiftState: shiftState,
            isComposing: engine.isComposing
        )
    }

    private func handleBackspaceTap() {
        if overlayHandwritingCanvas.hasInk {
            overlayHandwritingCanvas.undoLastStroke()
            return
        }
        if engine.isComposing {
            let snap = engine.deleteBackwardFromComposing(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            applySnapshot(snap)
        } else {
            textDocumentProxy.deleteBackward()
            let snap = engine.refreshPredictions(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            applySnapshot(snap)
        }
    }

    private func handleBackspaceSwipeStart() {
        swipeDeletedStack.removeAll()
        swipeClearedComposing = false

        if overlayHandwritingCanvas.hasInk {
            clearAllHandwritingState()
            swipeClearedComposing = true
            candidateBar.showStatusMessage("已清空笔迹")
            return
        }

        if engine.isComposing {
            let snap = engine.clearComposing(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            applySnapshot(snap)
            swipeClearedComposing = true
            candidateBar.showStatusMessage("已清空编码")
            return
        }

        let mode = CustomConfigStore.shared.config.backspaceSwipeMode
        candidateBar.showStatusMessage(mode == .deleteToPunctuation ? "松手删整句" : "左滑快删（右滑恢复）")
    }

    private func handleBackspaceSwipeDelta(_ steps: Int) {
        guard !swipeClearedComposing else { return }
        guard CustomConfigStore.shared.config.backspaceSwipeMode == .slideFastDelete else { return }

        if steps > 0 {
            for _ in 0..<steps {
                if let before = textDocumentProxy.documentContextBeforeInput, let lastChar = before.last {
                    swipeDeletedStack.append(String(lastChar))
                    textDocumentProxy.deleteBackward()
                } else {
                    break
                }
            }
            candidateBar.showStatusMessage("已删 \(swipeDeletedStack.count) 字（右滑恢复）")
        } else if steps < 0 {
            for _ in 0..<abs(steps) {
                guard let restored = swipeDeletedStack.popLast() else { break }
                textDocumentProxy.insertText(restored)
            }
            candidateBar.showStatusMessage("已恢复（剩余删 \(swipeDeletedStack.count) 字）")
        }
    }

    private func handleBackspaceSwipeEnd(_ totalSteps: Int) {
        if swipeClearedComposing {
            swipeClearedComposing = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self = self, !self.engine.isComposing else { return }
                self.applySnapshot(self.engine.currentSnapshot())
            }
            return
        }

        let mode = CustomConfigStore.shared.config.backspaceSwipeMode
        if mode == .deleteToPunctuation {
            deleteToPreviousSentenceBoundary()
        } else if swipeDeletedStack.isEmpty && totalSteps >= 0 {
            deleteQuickWordChunk()
        }

        swipeDeletedStack.removeAll()
        let snap = engine.refreshPredictions(
            documentContextBefore: textDocumentProxy.documentContextBeforeInput
        )
        applySnapshot(snap)
    }

    private func deleteQuickWordChunk() {
        guard let before = textDocumentProxy.documentContextBeforeInput, !before.isEmpty else {
            textDocumentProxy.deleteBackward()
            return
        }
        let chars = Array(before)
        var countToDelete = 0

        if let last = chars.last, last.isASCII && (last.isLetter || last.isNumber || last == "'") {
            for ch in chars.reversed() {
                if ch.isASCII && (ch.isLetter || ch.isNumber || ch == "'") {
                    countToDelete += 1
                } else {
                    break
                }
            }
        } else {
            let stopSet = Set<Character>(["，", "。", "？", "！", "\n", ",", ".", "?", "!"])
            for ch in chars.reversed() {
                if countToDelete > 0 && stopSet.contains(ch) { break }
                countToDelete += 1
                if countToDelete >= 4 { break }
            }
        }
        for _ in 0..<max(1, countToDelete) {
            textDocumentProxy.deleteBackward()
        }
    }

    private func deleteToPreviousSentenceBoundary() {
        guard let before = textDocumentProxy.documentContextBeforeInput, !before.isEmpty else { return }
        let stopSet = Set<Character>(["，", "。", "？", "！", "；", "\n", ",", ".", "?", "!", ";"])
        let chars = Array(before)
        var countToDelete = 0
        for ch in chars.reversed() {
            if countToDelete > 0 && stopSet.contains(ch) { break }
            countToDelete += 1
            if countToDelete >= 24 { break }
        }
        for _ in 0..<max(1, countToDelete) {
            textDocumentProxy.deleteBackward()
        }
    }

    private func handleSpaceTap() {
        if let firstHw = activeHandwritingCandidates.first {
            commitCandidate(firstHw)
        } else if engine.isComposing, let first = engine.currentCandidates.first {
            commitCandidate(first)
        } else {
            textDocumentProxy.insertText(" ")
            let snap = engine.refreshPredictions(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            applySnapshot(snap)
        }
    }

    private func handleReturnTap() {
        if let firstHw = activeHandwritingCandidates.first {
            commitCandidate(firstHw)
        } else if engine.isComposing {
            let (raw, snap) = engine.commitRawComposing(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            if !raw.isEmpty {
                textDocumentProxy.insertText(raw)
            }
            applySnapshot(snap)
        } else {
            textDocumentProxy.insertText("\n")
            let snap = engine.refreshPredictions(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            applySnapshot(snap)
        }
    }

    private func handleDirectSymbolInsertion(_ symbol: String) {
        if !activeHandwritingCandidates.isEmpty, let firstHw = activeHandwritingCandidates.first {
            commitCandidate(firstHw)
        } else if engine.isComposing {
            commitTopIfComposing()
        }
        textDocumentProxy.insertText(symbol)
        let snap = engine.notifyDirectInsertion(
            symbol,
            documentContextBefore: textDocumentProxy.documentContextBeforeInput
        )
        applySnapshot(snap)
    }

    private func toggleLanguageMode() {
        if !activeHandwritingCandidates.isEmpty {
            clearAllHandwritingState()
        }
        if engine.isComposing {
            let (raw, _) = engine.commitRawComposing(
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            if !raw.isEmpty {
                textDocumentProxy.insertText(raw)
            }
        }
        let nextMode: InputLanguageMode = (engine.languageMode == .chinese) ? .english : .chinese
        shiftState = .lowercase
        let snap = engine.setLanguageMode(
            nextMode,
            documentContextBefore: textDocumentProxy.documentContextBeforeInput
        )
        applySnapshot(snap)
    }

    private func commitTopIfComposing() {
        guard engine.isComposing, let first = engine.currentCandidates.first else { return }
        commitCandidate(first)
    }

    private func commitCandidate(_ candidate: Candidate) {
        if candidate.source == .handwriting {
            clearAllHandwritingState()
            textDocumentProxy.insertText(candidate.text)
            let snap = engine.notifyDirectInsertion(
                candidate.text,
                documentContextBefore: textDocumentProxy.documentContextBeforeInput
            )
            applySnapshot(snap)
            return
        }

        let (textToInsert, snap) = engine.commitCandidate(
            candidate,
            documentContextBefore: textDocumentProxy.documentContextBeforeInput
        )
        if !textToInsert.isEmpty {
            textDocumentProxy.insertText(textToInsert)
        }
        applySnapshot(snap)
    }
}
