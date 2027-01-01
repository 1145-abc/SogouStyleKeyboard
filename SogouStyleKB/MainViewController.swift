import UIKit

/// Companion host app featuring:
/// - Tab 0: Setup guide, adaptive Return key test area, Pinyin/Shuangpin & core switches
/// - Tab 1: Hamster-style customization (height, swipe threshold, per-key swipeUp/swipeDown/longPress editor, handwriting settings, JSON import/export)
/// - Tab 2: Custom preset phrases (预设词) & custom bigram associations (自定义联想词) for both CN and EN
final class MainViewController: UIViewController {

    private let pageSegment = UISegmentedControl(items: ["测试与基础", "仓风自定义", "预设与联想词"])
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let defaultTextView = UITextView()
    private let searchField = UITextField()
    private let sendField = UITextField()

    private let editableKeyList = [
        "q", "w", "e", "r", "t", "y", "u", "i", "o", "p",
        "a", "s", "d", "f", "g", "h", "j", "k", "l",
        "z", "x", "c", "v", "b", "n", "m", "comma"
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "搜狗风 26 键 v1.4.10"
        view.backgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 1.0)
        setupBaseLayout()
        renderSelectedTab()
    }

    private func setupBaseLayout() {
        pageSegment.selectedSegmentIndex = 0
        pageSegment.translatesAutoresizingMaskIntoConstraints = false
        pageSegment.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        view.addSubview(pageSegment)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            pageSegment.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            pageSegment.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            pageSegment.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: pageSegment.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 6),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28)
        ])
    }

    @objc private func tabChanged() {
        view.endEditing(true)
        renderSelectedTab()
    }

    private func renderSelectedTab() {
        for sub in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        switch pageSegment.selectedSegmentIndex {
        case 0: buildBasicAndTestTab()
        case 1: buildHamsterCustomizationTab()
        default: buildPresetsAndBigramsTab()
        }
    }

    // MARK: - Tab 0: Setup & Live Test

    private func buildBasicAndTestTab() {
        let guideCard = makeCard(title: "启用键盘 & 手写集成")
        let guideLabel = makeBodyLabel(
            "1. 系统「设置」→「通用」→「键盘」→「键盘」→「添加新键盘…」→ 选择「搜狗风26键」。\n" +
            "2. 纯本地离线词库 + 苹果原生 Vision 离线手写，无需开启「完全访问」即可完整使用。\n" +
            "3. 在键盘候选栏左侧可直接点选「全拼/小鹤」切双拼、「手写」开独立手写面板、「叠写」在 26 键上直接手写！"
        )
        guideCard.addArrangedSubview(guideLabel)

        let settingsBtn = makePrimaryButton(title: "前往系统设置", action: #selector(openSystemSettings))
        guideCard.addArrangedSubview(settingsBtn)
        contentStack.addArrangedSubview(guideCard)

        let testCard = makeCard(title: "实时打字 / 手写 / 联想测试区")
        defaultTextView.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
        defaultTextView.textColor = .white
        defaultTextView.font = .systemFont(ofSize: 16)
        defaultTextView.layer.cornerRadius = 10
        defaultTextView.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        defaultTextView.returnKeyType = .default
        defaultTextView.heightAnchor.constraint(equalToConstant: 82).isActive = true
        testCard.addArrangedSubview(makeLabeledField("多行输入（回车显示：换行）", field: defaultTextView))

        configureTextField(searchField, placeholder: "测试搜索框（回车显示：搜索）", returnType: .search)
        testCard.addArrangedSubview(searchField)

        configureTextField(sendField, placeholder: "测试聊天框（回车显示：发送）", returnType: .send)
        testCard.addArrangedSubview(sendField)
        contentStack.addArrangedSubview(testCard)

        let coreCard = makeCard(title: "输入引擎偏好")
        let schemeSeg = UISegmentedControl(items: PinyinInputScheme.allCases.map { $0.shortName })
        schemeSeg.selectedSegmentIndex = PinyinInputScheme.allCases.firstIndex(of: KeyboardSettings.shared.pinyinScheme) ?? 0
        schemeSeg.addTarget(self, action: #selector(schemeChanged(_:)), for: .valueChanged)
        coreCard.addArrangedSubview(makeLabeledField("拼音方案（全拼 / 常见双拼）", field: schemeSeg))

        coreCard.addArrangedSubview(makeToggleRow("模糊音（z/zh, c/ch, s/sh, n/l, an/ang...）", isOn: KeyboardSettings.shared.fuzzyPinyinEnabled) {
            KeyboardSettings.shared.fuzzyPinyinEnabled = $0
        })
        coreCard.addArrangedSubview(makeToggleRow("中英上屏后连续联想 & 标点预测", isOn: KeyboardSettings.shared.smartPredictionEnabled) {
            KeyboardSettings.shared.smartPredictionEnabled = $0
        })
        coreCard.addArrangedSubview(makeToggleRow("英文选词上屏自动补空格", isOn: KeyboardSettings.shared.englishAutoSpaceEnabled) {
            KeyboardSettings.shared.englishAutoSpaceEnabled = $0
        })
        coreCard.addArrangedSubview(makeToggleRow("打字震动反馈（默认关闭）", isOn: KeyboardSettings.shared.hapticFeedbackEnabled) {
            KeyboardSettings.shared.hapticFeedbackEnabled = $0
        })
        contentStack.addArrangedSubview(coreCard)

        let diagCard = makeCard(title: "纠错数据自动上报（私有 GitHub 仓库）")
        diagCard.addArrangedSubview(makeBodyLabel(
            "目标私有仓库：1145-abc/SogouStyleKB-Logs（仅你自己与授权助手可见，源码和 IPA 不含任何密钥）。\n" +
            "1. 点下方按钮打开 GitHub 创建 Fine-grained Token：Repository access 选 Only select repositories → SogouStyleKB-Logs，权限只勾 Contents: Read and write。\n" +
            "2. 生成并复制 Token 后，切到任意输入框打开本键盘，点左上角 ⌄ → 底部「日志」→「绑定剪贴板 Token」。\n" +
            "3. 绑定后后台自动批量上传 26 键触控偏移、邻键误按与纠错样本（密码框/验证码框自动停采，随时可在抽屉切换「纯坐标零汉字」或关闭）。"
        ))
        diagCard.addArrangedSubview(makePrimaryButton(title: "前往 GitHub 创建专用 Token", action: #selector(openGitHubTokenPage)))
        contentStack.addArrangedSubview(diagCard)
    }

    @objc private func openGitHubTokenPage() {
        if let url = URL(string: "https://github.com/settings/personal-access-tokens/new") {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - Tab 1: Hamster-Style Customization

    private func buildHamsterCustomizationTab() {
        let cfg = CustomConfigStore.shared.config

        // 1. Layout & Feel
        let feelCard = makeCard(title: "外观、配色、字号与手感")
        let colorSeg = UISegmentedControl(items: KeyboardColorScheme.allCases.map { $0.shortName })
        colorSeg.selectedSegmentIndex = KeyboardColorScheme.allCases.firstIndex(of: cfg.colorScheme) ?? 0
        colorSeg.addTarget(self, action: #selector(colorSchemeChanged(_:)), for: .valueChanged)
        feelCard.addArrangedSubview(makeLabeledField("界面配色（默认透明白/灰玻璃，自动跟随深浅模式）", field: colorSeg))

        let heightSeg = UISegmentedControl(items: KeyboardHeightPreset.allCases.map { $0.displayName })
        heightSeg.selectedSegmentIndex = KeyboardHeightPreset.allCases.firstIndex(of: cfg.heightPreset) ?? 1
        heightSeg.addTarget(self, action: #selector(heightPresetChanged(_:)), for: .valueChanged)
        feelCard.addArrangedSubview(makeLabeledField("键盘高度", field: heightSeg))

        feelCard.addArrangedSubview(makeSliderRow(
            title: "候选栏字体大小",
            value: Float(cfg.candidateFontSize),
            min: 15,
            max: 24,
            format: "%.0f pt"
        ) { val in
            CustomConfigStore.shared.update { $0.candidateFontSize = CGFloat(round(val)) }
        })

        feelCard.addArrangedSubview(makeSliderRow(
            title: "编码区字体大小",
            value: Float(cfg.composingFontSize),
            min: 10,
            max: 16,
            format: "%.0f pt"
        ) { val in
            CustomConfigStore.shared.update { $0.composingFontSize = CGFloat(round(val)) }
        })

        feelCard.addArrangedSubview(makeSliderRow(
            title: "候选栏高度",
            value: Float(cfg.candidateBarHeight),
            min: 38,
            max: 54,
            format: "%.0f pt"
        ) { val in
            CustomConfigStore.shared.update { $0.candidateBarHeight = CGFloat(round(val)) }
        })

        let bsModeSeg = UISegmentedControl(items: BackspaceSwipeLeftMode.allCases.map { $0.displayName })
        bsModeSeg.selectedSegmentIndex = BackspaceSwipeLeftMode.allCases.firstIndex(of: cfg.backspaceSwipeMode) ?? 0
        bsModeSeg.addTarget(self, action: #selector(backspaceSwipeModeChanged(_:)), for: .valueChanged)
        feelCard.addArrangedSubview(makeLabeledField("删除键左滑快速删除（有编码时自动先清空编码）", field: bsModeSeg))

        feelCard.addArrangedSubview(makeToggleRow("打字震动反馈（默认关闭）", isOn: KeyboardSettings.shared.hapticFeedbackEnabled) { isOn in
            KeyboardSettings.shared.hapticFeedbackEnabled = isOn
        })
        feelCard.addArrangedSubview(makeToggleRow("启用仓风下划手势（默认关闭，防误触）", isOn: cfg.enableSwipeDown) { isOn in
            CustomConfigStore.shared.update { $0.enableSwipeDown = isOn }
        })
        feelCard.addArrangedSubview(makeToggleRow("按键上方显示上划角标", isOn: cfg.showTopHints) { isOn in
            CustomConfigStore.shared.update { $0.showTopHints = isOn }
        })
        feelCard.addArrangedSubview(makeToggleRow("按键下方显示下划角标", isOn: cfg.showBottomHints) { isOn in
            CustomConfigStore.shared.update { $0.showBottomHints = isOn }
        })
        feelCard.addArrangedSubview(makeToggleRow("按键点击放大预览气泡", isOn: cfg.showKeyPopup) { isOn in
            CustomConfigStore.shared.update { $0.showKeyPopup = isOn }
        })
        feelCard.addArrangedSubview(makeToggleRow("手写高精度识别（老机型可关闭降内存）", isOn: cfg.handwritingHighAccuracy) { isOn in
            CustomConfigStore.shared.update { $0.handwritingHighAccuracy = isOn }
        })

        feelCard.addArrangedSubview(makeSliderRow(
            title: "划动触发距离",
            value: Float(cfg.swipeThreshold),
            min: 12,
            max: 30,
            format: "%.0f pt"
        ) { val in
            CustomConfigStore.shared.update { $0.swipeThreshold = CGFloat(val) }
        })

        feelCard.addArrangedSubview(makeSliderRow(
            title: "长按触发时长",
            value: Float(cfg.longPressDuration),
            min: 0.22,
            max: 0.55,
            format: "%.2f s"
        ) { val in
            CustomConfigStore.shared.update { $0.longPressDuration = Double(val) }
        })

        feelCard.addArrangedSubview(makeSliderRow(
            title: "手写停顿识别延迟",
            value: Float(cfg.handwritingAutoDelay),
            min: 0.25,
            max: 0.85,
            format: "%.2f s"
        ) { val in
            CustomConfigStore.shared.update { $0.handwritingAutoDelay = Double(val) }
        })
        contentStack.addArrangedSubview(feelCard)

        // 2. Per-Key Swipe Editor
        let keyCard = makeCard(title: "单键上划 / 下划 / 长按自定义")
        keyCard.addArrangedSubview(makeBodyLabel(
            "点击任意键可修改其上划、下划、长按输出内容。支持直接填字符/短语，也支持指令：" +
            "#left(左移) #right(右移) #clear(清码) #delword(删词) #handwriting(手写) #overlay(叠写) #scheme(切方案) #lang(中英)"
        ))

        let gridStack = UIStackView()
        gridStack.axis = .vertical
        gridStack.spacing = 6
        let perRow = 7
        var idx = 0
        while idx < editableKeyList.count {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 6
            for _ in 0..<perRow {
                if idx < editableKeyList.count {
                    let keyId = editableKeyList[idx]
                    let btn = UIButton(type: .system)
                    let label = (keyId == "comma") ? "，" : keyId.uppercased()
                    let upPreview = cfg.keyProfiles[keyId]?.swipeUp.displayLabel ?? ""
                    btn.setTitle("\(label)\n\(upPreview)", for: .normal)
                    btn.titleLabel?.numberOfLines = 2
                    btn.titleLabel?.textAlignment = .center
                    btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
                    btn.setTitleColor(.white, for: .normal)
                    btn.backgroundColor = UIColor(white: 1.0, alpha: 0.11)
                    btn.layer.cornerRadius = 8
                    btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
                    btn.tag = idx
                    btn.addTarget(self, action: #selector(editKeyTapped(_:)), for: .touchUpInside)
                    row.addArrangedSubview(btn)
                } else {
                    row.addArrangedSubview(UIView())
                }
                idx += 1
            }
            gridStack.addArrangedSubview(row)
        }
        keyCard.addArrangedSubview(gridStack)
        contentStack.addArrangedSubview(keyCard)

        // 3. JSON Import / Export / Reset
        let ioCard = makeCard(title: "配置导入 / 导出（类仓输入法 JSON）")
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 8
        row.addArrangedSubview(makeSecondaryButton(title: "复制 JSON", action: #selector(exportConfigJSON)))
        row.addArrangedSubview(makeSecondaryButton(title: "粘贴导入", action: #selector(importConfigJSON)))
        row.addArrangedSubview(makeDangerButton(title: "恢复默认", action: #selector(resetConfigDefault)))
        ioCard.addArrangedSubview(row)
        contentStack.addArrangedSubview(ioCard)
    }

    // MARK: - Tab 2: Custom Presets & Bigrams

    private func buildPresetsAndBigramsTab() {
        let cfg = CustomConfigStore.shared.config

        // Custom preset phrases (编码 -> 预设短语，中英通用)
        let phraseCard = makeCard(title: "自定义预设词 / 快捷短语（中英通用）")
        phraseCard.addArrangedSubview(makeBodyLabel("输入自定义编码时直接置顶候选（例：yx → 邮箱、ok → 好的，没问题！、omw → On my way!）"))
        phraseCard.addArrangedSubview(makePrimaryButton(title: "+ 新增预设词", action: #selector(addCustomPhraseTapped)))

        for (index, item) in cfg.customPhrases.enumerated() {
            phraseCard.addArrangedSubview(makeRemovableRow(
                leftText: item.code,
                rightText: item.text,
                tag: index,
                deleteAction: #selector(deletePhraseTapped(_:))
            ))
        }
        contentStack.addArrangedSubview(phraseCard)

        // Custom bigram associations (触发词 -> 联想词，中英通用)
        let bgCard = makeCard(title: "自定义联想词规则（上屏后优先弹出）")
        bgCard.addArrangedSubview(makeBodyLabel("支持中文与英文触发词（例：今天 → 摸鱼、吗 → ？、thank → you），会叠加到内置词库与个人习惯学习之上。"))
        bgCard.addArrangedSubview(makePrimaryButton(title: "+ 新增联想规则", action: #selector(addCustomBigramTapped)))

        for (index, item) in cfg.customBigrams.enumerated() {
            bgCard.addArrangedSubview(makeRemovableRow(
                leftText: "\(item.trigger) →",
                rightText: item.nextText,
                tag: index,
                deleteAction: #selector(deleteBigramTapped(_:))
            ))
        }
        contentStack.addArrangedSubview(bgCard)
    }

    // MARK: - Interactive Actions

    @objc private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    @objc private func schemeChanged(_ sender: UISegmentedControl) {
        let schemes = PinyinInputScheme.allCases
        guard sender.selectedSegmentIndex >= 0 && sender.selectedSegmentIndex < schemes.count else { return }
        KeyboardSettings.shared.pinyinScheme = schemes[sender.selectedSegmentIndex]
    }

    @objc private func colorSchemeChanged(_ sender: UISegmentedControl) {
        let schemes = KeyboardColorScheme.allCases
        guard sender.selectedSegmentIndex >= 0 && sender.selectedSegmentIndex < schemes.count else { return }
        let selected = schemes[sender.selectedSegmentIndex]
        CustomConfigStore.shared.update { $0.colorScheme = selected }
    }

    @objc private func heightPresetChanged(_ sender: UISegmentedControl) {
        let presets = KeyboardHeightPreset.allCases
        guard sender.selectedSegmentIndex >= 0 && sender.selectedSegmentIndex < presets.count else { return }
        let selected = presets[sender.selectedSegmentIndex]
        CustomConfigStore.shared.update { $0.heightPreset = selected }
    }

    @objc private func backspaceSwipeModeChanged(_ sender: UISegmentedControl) {
        let modes = BackspaceSwipeLeftMode.allCases
        guard sender.selectedSegmentIndex >= 0 && sender.selectedSegmentIndex < modes.count else { return }
        let selected = modes[sender.selectedSegmentIndex]
        CustomConfigStore.shared.update { $0.backspaceSwipeMode = selected }
    }

    @objc private func editKeyTapped(_ sender: UIButton) {
        guard sender.tag >= 0 && sender.tag < editableKeyList.count else { return }
        let keyId = editableKeyList[sender.tag]
        let displayKey = (keyId == "comma") ? "逗号 ," : keyId.uppercased()
        let profile = CustomConfigStore.shared.profile(forKey: keyId)
            ?? KeySwipeProfile(swipeUp: .none, swipeDown: .none, longPress: .none)

        let alert = UIAlertController(
            title: "自定义按键「\(displayKey)」",
            message: "填任意字符/短语，或指令如 #left #right #clear #handwriting #overlay #scheme（留空表示禁用）",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "上划动作"
            tf.text = profile.swipeUp.commandRepresentation
        }
        alert.addTextField { tf in
            tf.placeholder = "下划动作"
            tf.text = profile.swipeDown.commandRepresentation
        }
        alert.addTextField { tf in
            tf.placeholder = "长按动作"
            tf.text = profile.longPress.commandRepresentation
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self] _ in
            let upRaw = alert.textFields?[0].text ?? ""
            let downRaw = alert.textFields?[1].text ?? ""
            let lpRaw = alert.textFields?[2].text ?? ""
            CustomConfigStore.shared.update { cfg in
                cfg.keyProfiles[keyId] = KeySwipeProfile(
                    swipeUp: KeyCustomAction.parse(upRaw),
                    swipeDown: KeyCustomAction.parse(downRaw),
                    longPress: KeyCustomAction.parse(lpRaw)
                )
            }
            self?.renderSelectedTab()
        })
        present(alert, animated: true)
    }

    @objc private func exportConfigJSON() {
        guard let json = CustomConfigStore.shared.exportJSONString() else { return }
        UIPasteboard.general.string = json
        showToastAlert(title: "已复制配置 JSON", message: "所有划动键位、手写参数、预设词与联想规则已复制到剪贴板，可随时备份分享。")
    }

    @objc private func importConfigJSON() {
        guard let pasted = UIPasteboard.general.string, !pasted.isEmpty else {
            showToastAlert(title: "剪贴板为空", message: "请先复制有效的配置 JSON 后再导入。")
            return
        }
        if CustomConfigStore.shared.importJSONString(pasted) {
            renderSelectedTab()
            showToastAlert(title: "导入成功", message: "自定义配置已生效。")
        } else {
            showToastAlert(title: "导入失败", message: "剪贴板内容不是合法的键盘配置 JSON。")
        }
    }

    @objc private func resetConfigDefault() {
        let alert = UIAlertController(title: "恢复默认配置？", message: "将还原为默认仿搜狗 26 键布局与示例预设词。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "恢复默认", style: .destructive) { [weak self] _ in
            CustomConfigStore.shared.resetToDefault()
            self?.renderSelectedTab()
        })
        present(alert, animated: true)
    }

    @objc private func addCustomPhraseTapped() {
        let alert = UIAlertController(title: "新增预设词 / 快捷短语", message: "支持英文或拼音缩写编码", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "触发编码（如 yx / dz / omw）" }
        alert.addTextField { $0.placeholder = "候选上屏内容" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "添加", style: .default) { [weak self] _ in
            let code = (alert.textFields?[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let text = (alert.textFields?[1].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty && !text.isEmpty else { return }
            CustomConfigStore.shared.update { cfg in
                cfg.customPhrases.insert(CustomPhraseEntry(code: code, text: text), at: 0)
            }
            self?.renderSelectedTab()
        })
        present(alert, animated: true)
    }

    @objc private func deletePhraseTapped(_ sender: UIButton) {
        let idx = sender.tag
        CustomConfigStore.shared.update { cfg in
            guard idx >= 0 && idx < cfg.customPhrases.count else { return }
            cfg.customPhrases.remove(at: idx)
        }
        renderSelectedTab()
    }

    @objc private func addCustomBigramTapped() {
        let alert = UIAlertController(title: "新增联想规则", message: "上屏触发词后立即优先推荐下一词", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "前词（如 今天 / 吗 / thank）" }
        alert.addTextField { $0.placeholder = "联想下词（如 摸鱼 / ？ / you）" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "添加", style: .default) { [weak self] _ in
            let trigger = (alert.textFields?[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let nextText = (alert.textFields?[1].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trigger.isEmpty && !nextText.isEmpty else { return }
            CustomConfigStore.shared.update { cfg in
                cfg.customBigrams.insert(CustomBigramEntry(trigger: trigger, nextText: nextText), at: 0)
            }
            self?.renderSelectedTab()
        })
        present(alert, animated: true)
    }

    @objc private func deleteBigramTapped(_ sender: UIButton) {
        let idx = sender.tag
        CustomConfigStore.shared.update { cfg in
            guard idx >= 0 && idx < cfg.customBigrams.count else { return }
            cfg.customBigrams.remove(at: idx)
        }
        renderSelectedTab()
    }

    // MARK: - UI Factory Helpers

    private func showToastAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }

    private func makeCard(title: String) -> UIStackView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = 11
        container.backgroundColor = UIColor(white: 1.0, alpha: 0.06)
        container.layer.cornerRadius = 14
        container.layer.borderWidth = 0.5
        container.layer.borderColor = UIColor(white: 1.0, alpha: 0.12).cgColor
        container.isLayoutMarginsRelativeArrangement = true
        container.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .white
        container.addArrangedSubview(titleLabel)
        return container
    }

    private func makeBodyLabel(_ text: String) -> UILabel {
        let lbl = UILabel()
        lbl.numberOfLines = 0
        lbl.font = .systemFont(ofSize: 13)
        lbl.textColor = UIColor(white: 0.78, alpha: 1.0)
        lbl.text = text
        return lbl
    }

    private func makeLabeledField(_ label: String, field: UIView) -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 6
        let lbl = UILabel()
        lbl.text = label
        lbl.font = .systemFont(ofSize: 13)
        lbl.textColor = UIColor(white: 0.80, alpha: 1.0)
        stack.addArrangedSubview(lbl)
        stack.addArrangedSubview(field)
        return stack
    }

    private func configureTextField(_ field: UITextField, placeholder: String, returnType: UIReturnKeyType) {
        field.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
        field.textColor = .white
        field.font = .systemFont(ofSize: 15)
        field.layer.cornerRadius = 10
        field.returnKeyType = returnType
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor(white: 0.55, alpha: 1.0)]
        )
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 42))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 42).isActive = true
    }

    private func makePrimaryButton(title: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        btn.setTitleColor(.white, for: .normal)
        btn.backgroundColor = UIColor(red: 0.16, green: 0.50, blue: 0.96, alpha: 1.0)
        btn.layer.cornerRadius = 10
        btn.heightAnchor.constraint(equalToConstant: 40).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeSecondaryButton(title: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        btn.setTitleColor(.white, for: .normal)
        btn.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
        btn.layer.cornerRadius = 9
        btn.heightAnchor.constraint(equalToConstant: 38).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeDangerButton(title: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        btn.setTitleColor(UIColor(red: 1.0, green: 0.45, blue: 0.45, alpha: 1.0), for: .normal)
        btn.backgroundColor = UIColor(red: 0.85, green: 0.22, blue: 0.22, alpha: 0.20)
        btn.layer.cornerRadius = 9
        btn.heightAnchor.constraint(equalToConstant: 38).isActive = true
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func makeToggleRow(_ title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10

        let lbl = UILabel()
        lbl.text = title
        lbl.numberOfLines = 0
        lbl.font = .systemFont(ofSize: 14)
        lbl.textColor = UIColor(white: 0.90, alpha: 1.0)

        let toggle = ClosureSwitch(isOn: isOn, onChange: onChange)
        toggle.onTintColor = UIColor(red: 0.16, green: 0.50, blue: 0.96, alpha: 1.0)

        row.addArrangedSubview(lbl)
        row.addArrangedSubview(toggle)
        return row
    }

    private func makeSliderRow(
        title: String,
        value: Float,
        min: Float,
        max: Float,
        format: String,
        displayScale: Float = 1.0,
        onChange: @escaping (Float) -> Void
    ) -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 4

        let header = UIStackView()
        header.axis = .horizontal
        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = .systemFont(ofSize: 13.5)
        titleLbl.textColor = UIColor(white: 0.88, alpha: 1.0)

        let valueLbl = UILabel()
        valueLbl.text = String(format: format, value * displayScale)
        valueLbl.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        valueLbl.textColor = UIColor(red: 0.46, green: 0.80, blue: 1.0, alpha: 1.0)
        valueLbl.textAlignment = .right

        header.addArrangedSubview(titleLbl)
        header.addArrangedSubview(valueLbl)

        let slider = ClosureSlider(min: min, max: max, value: value) { newVal in
            valueLbl.text = String(format: format, newVal * displayScale)
            onChange(newVal)
        }
        slider.minimumTrackTintColor = UIColor(red: 0.16, green: 0.50, blue: 0.96, alpha: 1.0)

        stack.addArrangedSubview(header)
        stack.addArrangedSubview(slider)
        return stack
    }

    private func makeRemovableRow(leftText: String, rightText: String, tag: Int, deleteAction: Selector) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.backgroundColor = UIColor(white: 1.0, alpha: 0.06)
        row.layer.cornerRadius = 9
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 8)

        let leftLbl = UILabel()
        leftLbl.text = leftText
        leftLbl.font = .systemFont(ofSize: 14, weight: .semibold)
        leftLbl.textColor = UIColor(red: 0.46, green: 0.80, blue: 1.0, alpha: 1.0)
        leftLbl.setContentHuggingPriority(.required, for: .horizontal)

        let rightLbl = UILabel()
        rightLbl.text = rightText
        rightLbl.font = .systemFont(ofSize: 14)
        rightLbl.textColor = .white
        rightLbl.numberOfLines = 1
        rightLbl.lineBreakMode = .byTruncatingTail

        let delBtn = UIButton(type: .system)
        delBtn.tag = tag
        delBtn.setTitle("删除", for: .normal)
        delBtn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
        delBtn.setTitleColor(UIColor(red: 1.0, green: 0.45, blue: 0.45, alpha: 1.0), for: .normal)
        delBtn.setContentHuggingPriority(.required, for: .horizontal)
        delBtn.addTarget(self, action: deleteAction, for: .touchUpInside)

        row.addArrangedSubview(leftLbl)
        row.addArrangedSubview(rightLbl)
        row.addArrangedSubview(delBtn)
        return row
    }
}

private final class ClosureSwitch: UISwitch {
    private let onChange: (Bool) -> Void

    init(isOn: Bool, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        self.isOn = isOn
        addTarget(self, action: #selector(valueDidChange), for: .valueChanged)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func valueDidChange() {
        onChange(isOn)
    }
}

private final class ClosureSlider: UISlider {
    private let onChange: (Float) -> Void

    init(min: Float, max: Float, value: Float, onChange: @escaping (Float) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        self.minimumValue = min
        self.maximumValue = max
        self.value = value
        addTarget(self, action: #selector(valueDidChange), for: .valueChanged)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func valueDidChange() {
        onChange(value)
    }
}
