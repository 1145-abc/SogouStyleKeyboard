import UIKit

public final class KeyboardViewController: UIInputViewController {

    private enum PanelMode {
        case qwerty
        case numpad
        case symbols
        case handwriting
    }

    /// Smart auto-pairing brackets & quotes: typing opening bracket inserts pair and moves cursor right into the middle!
    private static let autoPairMap: [String: String] = [
        "（": "）",
        "(": ")",
        "【": "】",
        "[": "]",
        "「": "」",
        "『": "』",
        "《": "》",
        "〈": "〉",
        "{": "}",
        "“": "”",
        "‘": "’"
    ]
    private static let closingPairChars: Set<String> = Set(autoPairMap.values)
    private static let prePairedSymbols: Set<String> = [
        "（）", "()", "【】", "[]", "「」", "『』", "《》", "〈〉", "{}", "“”", "‘’"
    ]
    /// Punctuation marks that automatically strip an immediately preceding English auto-inserted space
    /// (so typing `hello` + `.` or `example` + `.` produces `hello.` / `example.` instead of `hello .`).
    private static let spaceEatingPunctuation: Set<String> = [
        ",", ".", "!", "?", ":", ";", ")", "]", "}", "'", "\"", "%", "/", "-", "_", "@",
        "，", "。", "！", "？", "：", "；", "、", "）", "】", "」", "』", "》", "〉", "”", "’"
    ]

    private let engine = InputEngine()
    private let handwritingRecognizer = HandwritingRecognizer()

    private let rootContainer = UIView()
    private let bodyContainer = UIView()
    private let candidateBar = CandidateBarView()
    private let qwertyView = QwertyKeyboardView()
    private let overlayHandwritingCanvas = HandwritingCanvasView()
    private let numpadView = NumpadKeyboardView()
    private let symbolView = SymbolKeyboardView()
    private let handwritingView = HandwritingKeyboardView()
    private let drawerView = KeyboardDrawerView()
    private let expandedOverlay = ExpandedCandidatesOverlayView()

    private var candidateBarHeightConstraint: NSLayoutConstraint?
    private var bodyHeightConstraint: NSLayoutConstraint?
    private var lastLaidOutSize: CGSize = .zero
    private var panelMode: PanelMode = .qwerty
    private var shiftState: ShiftState = .lowercase
    private var isCandidatesExpanded: Bool = false
    private var isDrawerOpen: Bool = false
    private var isOverlayHandwritingEnabled: Bool = false
    private var activeHandwritingCandidates: [Candidate] = []
    private var swipeDeletedStack: [String] = []
    private var swipeClearedComposing: Bool = false
    private var suppressTextDidChangeUntil: CFAbsoluteTime = 0
    private var cachedDocContext: String = ""
    private var lastInsertedAutoSpace: Bool = false

    public override func viewDidLoad() {
        super.viewDidLoad()
        setupHierarchy()
        wireCallbacks()
        reloadCustomization()
        applyPanelMode(.qwerty)
        refreshReturnKeyAppearance()

        let initialCtx = textDocumentProxy.documentContextBeforeInput ?? ""
        cachedDocContext = String(initialCtx.suffix(36))
        let initialSnap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
        applySnapshot(initialSnap)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        inputView?.allowsSelfSizing = true
        // Do NOT read UIPasteboard automatically on keyboard appear (avoids iOS 'Allow Paste' popup spam!).
        // Clipboard is read only on-demand when the user opens the Clipboard drawer panel.
        updateSystemAppearanceMode()
        reloadCustomization()
        refreshReturnKeyAppearance()
        syncDiagnosticsSecureState()
        let ctx = textDocumentProxy.documentContextBeforeInput ?? ""
        cachedDocContext = String(ctx.suffix(36))
        applyEnglishAutoCapitalizationIfNeeded()
        if !engine.isComposing && activeHandwritingCandidates.isEmpty {
            let snap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
            applySnapshot(snap)
        }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        qwertyView.cancelAllActiveTouches()
        TypingDiagnosticsStore.shared.maybeAutoUpload(hasFullAccess: hasFullAccess)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let curSize = view.bounds.size
        guard curSize.width > 0 && curSize.height > 0 else { return }
        if curSize != lastLaidOutSize {
            lastLaidOutSize = curSize
            TypingDiagnosticsStore.shared.updateGeometry(keyboardSize: curSize, screenSize: UIScreen.main.bounds.size)
            qwertyView.setNeedsLayout()
            numpadView.setNeedsLayout()
            symbolView.setNeedsLayout()
            handwritingView.setNeedsLayout()
            candidateBar.setNeedsLayout()
            drawerView.setNeedsLayout()
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        let styleChanged = previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle
        let sizeChanged = previousTraitCollection?.verticalSizeClass != traitCollection.verticalSizeClass
        if styleChanged || sizeChanged {
            updateSystemAppearanceMode()
            reloadCustomization()
        }
    }

    public override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // Skip redundant double-refresh immediately after our own insertText/deleteBackward!
        if CFAbsoluteTimeGetCurrent() < suppressTextDidChangeUntil {
            return
        }
        lastInsertedAutoSpace = false
        let prevDark = KeyboardTheme.systemIsDark
        updateSystemAppearanceMode()
        if prevDark != KeyboardTheme.systemIsDark {
            reloadCustomization()
        }
        refreshReturnKeyAppearance()
        syncDiagnosticsSecureState()
        let ctx = textDocumentProxy.documentContextBeforeInput ?? ""
        cachedDocContext = String(ctx.suffix(36))
        applyEnglishAutoCapitalizationIfNeeded()
        if !engine.isComposing && activeHandwritingCandidates.isEmpty {
            let snap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
            applySnapshot(snap)
        }
    }

    /// English Auto-Capitalization: automatically enables Shift at the start of an input field
    /// and immediately after sentence-ending punctuation (`.`, `!`, `?`, `。`, `！`, `？`, `\n`).
    private func applyEnglishAutoCapitalizationIfNeeded() {
        guard engine.languageMode == .english, !engine.isComposing, shiftState != .capsLocked else { return }
        let autoCapType = textDocumentProxy.autocapitalizationType ?? .sentences
        switch autoCapType {
        case .none:
            shiftState = .lowercase
        case .allCharacters:
            shiftState = .shifted
        case .words:
            if cachedDocContext.isEmpty || cachedDocContext.last?.isWhitespace == true {
                shiftState = .shifted
            } else {
                shiftState = .lowercase
            }
        case .sentences:
            shiftState = shouldAutoCapitalizeSentence(cachedDocContext) ? .shifted : .lowercase
        @unknown default:
            shiftState = shouldAutoCapitalizeSentence(cachedDocContext) ? .shifted : .lowercase
        }
    }

    private func shouldAutoCapitalizeSentence(_ context: String) -> Bool {
        // Trim only horizontal spaces/tabs so trailing newline still triggers capitalization
        var trimmed = context
        while let last = trimmed.last, last == " " || last == "\t" {
            trimmed.removeLast()
        }
        guard let last = trimmed.last else { return true } // Start of empty input field!
        return last == "." || last == "!" || last == "?" || last == "。" || last == "！" || last == "？" || last == "\n"
    }

    private func insertTextFast(_ text: String) {
        suppressTextDidChangeUntil = CFAbsoluteTimeGetCurrent() + 0.16
        textDocumentProxy.insertText(text)
        cachedDocContext = String((cachedDocContext + text).suffix(36))
    }

    private func deleteBackwardFast() {
        suppressTextDidChangeUntil = CFAbsoluteTimeGetCurrent() + 0.16
        textDocumentProxy.deleteBackward()
        if !cachedDocContext.isEmpty {
            cachedDocContext.removeLast()
        }
    }

    /// Follows both the host app's `keyboardAppearance` (.dark/.light) and iOS system Dark Mode!
    private func updateSystemAppearanceMode() {
        let kbAppearance = textDocumentProxy.keyboardAppearance ?? .default
        switch kbAppearance {
        case .dark:
            KeyboardTheme.systemIsDark = true
        case .light:
            KeyboardTheme.systemIsDark = false
        default:
            KeyboardTheme.systemIsDark = (traitCollection.userInterfaceStyle == .dark)
        }
    }

    // MARK: - Setup & Customization Reload

    private func setupHierarchy() {
        // Visually invisible 1.5% alpha backing: lets native iOS Liquid Glass shine cleanly through
        // with ZERO seam while preventing iOS 27 remote CALayerHost from passing alpha==0 touches through!
        view.backgroundColor = KeyboardTheme.touchCaptureClear
        inputView?.allowsSelfSizing = true

        rootContainer.translatesAutoresizingMaskIntoConstraints = false
        rootContainer.backgroundColor = KeyboardTheme.touchCaptureClear
        view.addSubview(rootContainer)

        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        bodyContainer.translatesAutoresizingMaskIntoConstraints = false
        bodyContainer.backgroundColor = KeyboardTheme.touchCaptureClear
        rootContainer.addSubview(candidateBar)
        rootContainer.addSubview(bodyContainer)

        let barH = KeyboardTheme.candidateBarHeight
        let bodyH = currentTargetBodyHeight()
        let barHC = candidateBar.heightAnchor.constraint(equalToConstant: barH)
        barHC.priority = UILayoutPriority(999)
        let bodyHC = bodyContainer.heightAnchor.constraint(equalToConstant: bodyH)
        bodyHC.priority = UILayoutPriority(998)
        candidateBarHeightConstraint = barHC
        bodyHeightConstraint = bodyHC

        NSLayoutConstraint.activate([
            rootContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rootContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rootContainer.topAnchor.constraint(equalTo: view.topAnchor),
            rootContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            candidateBar.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            candidateBar.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            candidateBar.topAnchor.constraint(equalTo: rootContainer.topAnchor),
            barHC,

            bodyContainer.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            bodyContainer.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            bodyContainer.topAnchor.constraint(equalTo: candidateBar.bottomAnchor),
            bodyContainer.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor),
            bodyHC
        ])

        func pinFull(_ child: UIView, inside parent: UIView) {
            child.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(child)
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
                child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
                child.topAnchor.constraint(equalTo: parent.topAnchor),
                child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
            ])
        }

        pinFull(qwertyView, inside: bodyContainer)

        overlayHandwritingCanvas.isTransparentOverlayMode = true
        overlayHandwritingCanvas.isHidden = true
        pinFull(overlayHandwritingCanvas, inside: bodyContainer)

        pinFull(numpadView, inside: bodyContainer)
        pinFull(handwritingView, inside: bodyContainer)
        pinFull(symbolView, inside: rootContainer)

        drawerView.isHidden = true
        pinFull(drawerView, inside: bodyContainer)

        expandedOverlay.isHidden = true
        pinFull(expandedOverlay, inside: bodyContainer)
    }

    private func currentTargetBodyHeight() -> CGFloat {
        if traitCollection.verticalSizeClass == .compact {
            return 156
        }
        return CustomConfigStore.shared.config.heightPreset.rowsHeight
    }

    private func reloadCustomization() {
        CustomConfigStore.shared.reloadFromDisk()
        let cfg = CustomConfigStore.shared.config
        view.backgroundColor = KeyboardTheme.touchCaptureClear
        rootContainer.backgroundColor = KeyboardTheme.touchCaptureClear
        bodyContainer.backgroundColor = KeyboardTheme.touchCaptureClear
        qwertyView.applyCustomConfig(cfg)
        qwertyView.refreshThemeColors()
        numpadView.refreshThemeColors()
        symbolView.refreshThemeColors()
        handwritingView.refreshThemeColors()
        overlayHandwritingCanvas.refreshThemeColors()
        candidateBar.applyThemeAndTypography()
        expandedOverlay.refreshThemeColors()

        let barH = KeyboardTheme.candidateBarHeight
        let bodyH = currentTargetBodyHeight()
        var heightChanged = false
        if candidateBarHeightConstraint?.constant != barH {
            candidateBarHeightConstraint?.constant = barH
            heightChanged = true
        }
        if bodyHeightConstraint?.constant != bodyH {
            bodyHeightConstraint?.constant = bodyH
            heightChanged = true
        }
        if heightChanged {
            view.setNeedsUpdateConstraints()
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
        drawerView.onStatusToast = { [weak self] message in
            self?.flashToast(message)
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
            let ctx = self.textDocumentProxy.documentContextBeforeInput ?? ""
            self.cachedDocContext = String(ctx.suffix(36))
            self.applyEnglishAutoCapitalizationIfNeeded()
            let snap = self.engine.isComposing
                ? self.engine.currentSnapshot()
                : self.engine.refreshPredictions(documentContextBefore: self.cachedDocContext)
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
        qwertyView.cancelAllActiveTouches()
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

        case .toggleHaptics:
            let next = !KeyboardSettings.shared.hapticFeedbackEnabled
            KeyboardSettings.shared.hapticFeedbackEnabled = next
            drawerView.refreshState(isHandwritingPanel: panelMode == .handwriting, isOverlayEnabled: isOverlayHandwritingEnabled)
            flashToast(next ? "已开启打字震动" : "已关闭打字震动")

        case .toggleSwipeDown:
            let next = !CustomConfigStore.shared.config.enableSwipeDown
            CustomConfigStore.shared.update { $0.enableSwipeDown = next }
            reloadCustomization()
            flashToast(next ? "已开启下划手势" : "已关闭下划手势")

        case .diagnostics:
            drawerView.showDiagnosticsPanel(hasFullAccess: hasFullAccess)
        }
    }

    private func syncDiagnosticsSecureState() {
        let isSecure = textDocumentProxy.isSecureTextEntry == true
        let ct = textDocumentProxy.textContentType
        let sensitiveContent = (ct == .password || ct == .newPassword || ct == .oneTimeCode || ct == .creditCardNumber)
        TypingDiagnosticsStore.shared.isPausedForSecureField = isSecure || sensitiveContent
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
            cachedDocContext = String((textDocumentProxy.documentContextBeforeInput ?? "").suffix(36))
            applyEnglishAutoCapitalizationIfNeeded()
        case .moveCursorRight:
            textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
            cachedDocContext = String((textDocumentProxy.documentContextBeforeInput ?? "").suffix(36))
            applyEnglishAutoCapitalizationIfNeeded()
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
        lastInsertedAutoSpace = false
        syncDiagnosticsSecureState()
        if isDrawerOpen { setDrawerOpen(false) }
        if !activeHandwritingCandidates.isEmpty {
            clearAllHandwritingState()
        }
        // In Chinese mode (when not composing pinyin), tapping Shift lets you directly input uppercase English letters!
        // Single Shift = 1 uppercase letter then auto-reset; Double-tap CapsLock = continuous uppercase letters (e.g. API/GPT).
        if engine.languageMode == .chinese && !engine.isComposing && shiftState != .lowercase {
            let upper = letter.uppercased()
            insertTextFast(upper)
            if shiftState == .shifted {
                shiftState = .lowercase
            }
            let snap = engine.notifyDirectInsertion(upper, documentContextBefore: cachedDocContext)
            applySnapshot(snap)
            return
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
        lastInsertedAutoSpace = false
        if overlayHandwritingCanvas.hasInk {
            overlayHandwritingCanvas.undoLastStroke()
            return
        }
        if engine.isComposing {
            let snap = engine.deleteBackwardFromComposing(documentContextBefore: cachedDocContext)
            applyEnglishAutoCapitalizationIfNeeded()
            applySnapshot(snap)
        } else {
            // Smart empty-pair delete: hitting Backspace inside empty `（|）` or `(|)` deletes BOTH brackets cleanly!
            if let beforeLast = cachedDocContext.last,
               let expectedClosing = Self.autoPairMap[String(beforeLast)],
               let afterFirst = textDocumentProxy.documentContextAfterInput?.first,
               String(afterFirst) == expectedClosing {
                suppressTextDidChangeUntil = CFAbsoluteTimeGetCurrent() + 0.16
                textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
                textDocumentProxy.deleteBackward()
                textDocumentProxy.deleteBackward()
                if !cachedDocContext.isEmpty { cachedDocContext.removeLast() }
            } else {
                deleteBackwardFast()
            }
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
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
        cachedDocContext = String((textDocumentProxy.documentContextBeforeInput ?? "").suffix(36))
        applyEnglishAutoCapitalizationIfNeeded()
        let snap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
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
            lastInsertedAutoSpace = false
            insertTextFast(" ")
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
            applySnapshot(snap)
        }
    }

    private func handleReturnTap() {
        lastInsertedAutoSpace = false
        if let firstHw = activeHandwritingCandidates.first {
            commitCandidate(firstHw)
        } else if engine.isComposing {
            let (raw, snap) = engine.commitRawComposing(documentContextBefore: cachedDocContext)
            if !raw.isEmpty {
                insertTextFast(raw)
            }
            applyEnglishAutoCapitalizationIfNeeded()
            applySnapshot(snap)
        } else {
            insertTextFast("\n")
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.refreshPredictions(documentContextBefore: cachedDocContext)
            applySnapshot(snap)
        }
    }

    private func handleDirectSymbolInsertion(_ symbol: String) {
        if !activeHandwritingCandidates.isEmpty, let firstHw = activeHandwritingCandidates.first {
            commitCandidate(firstHw)
        } else if engine.isComposing {
            commitTopIfComposing()
        }

        // Smart English auto-space stripping: remove the auto-appended trailing space before punctuation
        // so `hello` + `,` -> `hello,` and `example` + `.` -> `example.` instead of `hello ,`!
        if lastInsertedAutoSpace && Self.spaceEatingPunctuation.contains(symbol) && cachedDocContext.hasSuffix(" ") {
            deleteBackwardFast()
        }
        lastInsertedAutoSpace = false

        // 1. Opening bracket / quote -> auto-insert full pair and move cursor straight into the middle!
        if let closing = Self.autoPairMap[symbol] {
            suppressTextDidChangeUntil = CFAbsoluteTimeGetCurrent() + 0.16
            textDocumentProxy.insertText(symbol + closing)
            textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
            cachedDocContext = String((cachedDocContext + symbol).suffix(36))
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.notifyDirectInsertion(symbol, documentContextBefore: cachedDocContext)
            applySnapshot(snap)
            return
        }

        // 2. Pre-paired bracket symbol (e.g. "（）", "()", "【】") -> insert and move cursor into the middle!
        if Self.prePairedSymbols.contains(symbol) {
            suppressTextDidChangeUntil = CFAbsoluteTimeGetCurrent() + 0.16
            textDocumentProxy.insertText(symbol)
            textDocumentProxy.adjustTextPosition(byCharacterOffset: -1)
            if let firstCh = symbol.first {
                cachedDocContext = String((cachedDocContext + String(firstCh)).suffix(36))
            }
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.notifyDirectInsertion(symbol, documentContextBefore: cachedDocContext)
            applySnapshot(snap)
            return
        }

        // 3. Smart closing overtype: if cursor is already right before the same closing bracket, step over it!
        if Self.closingPairChars.contains(symbol),
           let afterFirst = textDocumentProxy.documentContextAfterInput?.first,
           String(afterFirst) == symbol {
            suppressTextDidChangeUntil = CFAbsoluteTimeGetCurrent() + 0.16
            textDocumentProxy.adjustTextPosition(byCharacterOffset: 1)
            cachedDocContext = String((cachedDocContext + symbol).suffix(36))
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.notifyDirectInsertion(symbol, documentContextBefore: cachedDocContext)
            applySnapshot(snap)
            return
        }

        insertTextFast(symbol)
        applyEnglishAutoCapitalizationIfNeeded()
        let snap = engine.notifyDirectInsertion(symbol, documentContextBefore: cachedDocContext)
        applySnapshot(snap)
    }

    private func toggleLanguageMode() {
        if !activeHandwritingCandidates.isEmpty {
            clearAllHandwritingState()
        }
        if engine.isComposing {
            let (raw, _) = engine.commitRawComposing(documentContextBefore: cachedDocContext)
            if !raw.isEmpty {
                insertTextFast(raw)
            }
        }
        let nextMode: InputLanguageMode = (engine.languageMode == .chinese) ? .english : .chinese
        shiftState = .lowercase
        let ctx = textDocumentProxy.documentContextBeforeInput ?? cachedDocContext
        cachedDocContext = String(ctx.suffix(36))
        let snap = engine.setLanguageMode(nextMode, documentContextBefore: cachedDocContext)
        applyEnglishAutoCapitalizationIfNeeded()
        applySnapshot(snap)
    }

    private func commitTopIfComposing() {
        guard engine.isComposing, let first = engine.currentCandidates.first else { return }
        commitCandidate(first)
    }

    private func commitCandidate(_ candidate: Candidate) {
        KeyCapButton.hideGlobalCallout()
        if candidate.source == .handwriting {
            lastInsertedAutoSpace = false
            clearAllHandwritingState()
            insertTextFast(candidate.text)
            applyEnglishAutoCapitalizationIfNeeded()
            let snap = engine.notifyDirectInsertion(candidate.text, documentContextBefore: cachedDocContext)
            applySnapshot(snap)
            return
        }

        let (textToInsert, snap) = engine.commitCandidate(candidate, documentContextBefore: cachedDocContext)
        if candidate.source == .punctuation && lastInsertedAutoSpace && Self.spaceEatingPunctuation.contains(candidate.text) && cachedDocContext.hasSuffix(" ") {
            deleteBackwardFast()
        }
        if !textToInsert.isEmpty {
            insertTextFast(textToInsert)
        }
        lastInsertedAutoSpace = candidate.appendsTrailingSpace && textToInsert.hasSuffix(" ")
        applyEnglishAutoCapitalizationIfNeeded()
        applySnapshot(snap)
    }
}
