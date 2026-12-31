import Foundation
import UIKit

public struct EngineSnapshot {
    public let composingDisplay: String
    public let candidates: [Candidate]
    public let isShowingPredictions: Bool
}

/// Unified Chinese + English input engine featuring:
/// - Top-K ambiguous pinyin segmentation (`changan -> 长按/长安`, `fangan -> 方案/反感`, `xian -> 先/西安`)
/// - Smart CN/EN priority (`ge -> 个`, `an -> 按`, while `chatgpt -> ChatGPT`, `gemini -> Gemini`, `token -> token` rank #1!)
/// - Real QWERTY neighbor, transposition & missing-letter typo correction (`woxiag -> 我想`, `nihoa -> 你好`, never mutating valid 1-syllable `xiao`)
/// - Semantic Emoji & Symbol injection (`笑 -> 😂😄`, `百分比 -> %`)
/// - Real-time auto-compounding & bigram self-learning
public final class InputEngine {
    /// High-frequency everyday character priority for single-consonant & digraph initials
    /// (fixes alphabetical bias so `l -> 了`, `d -> 的`, `w -> 我`, `n -> 你`, `s -> 是`, `z -> 在`, `c -> 吃`, `b -> 不`!).
    private static let singleInitialTopChars: [String: [String]] = [
        "b": ["不", "把", "吧", "别", "被", "本", "比", "边", "变", "帮"],
        "c": ["吃", "从", "才", "错", "出", "成", "长", "次", "词", "差"],
        "d": ["的", "到", "大", "都", "对", "得", "但", "点", "等", "多"],
        "f": ["发", "放", "分", "方", "饭", "风", "非", "费", "服", "复"],
        "g": ["个", "给", "过", "跟", "高", "感", "干", "刚", "关", "国"],
        "h": ["好", "和", "还", "会", "很", "后", "话", "回", "哈", "喝"],
        "j": ["就", "进", "见", "觉", "叫", "加", "几", "家", "经", "机"],
        "k": ["看", "可", "快", "开", "块", "靠", "课", "客", "考", "口"],
        "l": ["了", "来", "里", "两", "老", "拉", "啦", "路", "离", "领"],
        "m": ["没", "吗", "们", "买", "慢", "忙", "嘛", "么", "明", "面"],
        "n": ["你", "那", "能", "呢", "年", "拿", "哪", "难", "女", "内"],
        "p": ["怕", "跑", "朋", "排", "拍", "旁", "胖", "陪", "碰", "拼"],
        "q": ["去", "请", "起", "前", "全", "钱", "气", "情", "却", "确"],
        "r": ["人", "让", "然", "如", "日", "认", "肉", "容", "热", "仍"],
        "s": ["是", "说", "上", "时", "什", "所", "三", "事", "水", "送"],
        "t": ["他", "她", "太", "它", "天", "头", "听", "同", "条", "挺"],
        "w": ["我", "为", "问", "完", "玩", "无", "万", "外", "晚", "网"],
        "x": ["想", "笑", "下", "小", "写", "谢", "先", "新", "行", "心"],
        "y": ["一", "有", "也", "要", "用", "又", "以", "已", "样", "意"],
        "z": ["在", "这", "中", "做", "再", "只", "自", "走", "找", "真"],
        "ch": ["吃", "出", "成", "长", "车", "常", "差", "穿", "错", "场"],
        "sh": ["是", "说", "上", "时", "什", "手", "少", "谁", "水", "事"],
        "zh": ["这", "中", "知", "只", "真", "找", "着", "走", "住", "做"]
    ]

    private let lexicon: LexiconStore
    private let segmenter: PinyinSegmenter
    private let habitStore: UserHabitStore
    private let predictor: PredictionEngine
    private let textChecker = UITextChecker()

    public private(set) var languageMode: InputLanguageMode = .chinese
    public private(set) var composingText: String = ""
    public private(set) var lastCommittedToken: String?
    public private(set) var currentCandidates: [Candidate] = []
    public private(set) var isShowingPredictions: Bool = false

    private var partialWordBuffer: String = ""
    private var partialPinyinBuffer: [String] = []

    // Tracks recently cleared OR backspace-edited mistyped code to learn user's personal typo & key-offset habits
    private var lastClearedRawCode: String?
    private var lastClearedTimestamp: TimeInterval = 0
    private var peakComposingBeforeDelete: String?
    private var peakDeleteTimestamp: TimeInterval = 0

    public var isComposing: Bool { !composingText.isEmpty }

    public init(
        lexicon: LexiconStore = .shared,
        habitStore: UserHabitStore = .shared
    ) {
        self.lexicon = lexicon
        self.lexicon.loadIfNeeded()
        self.segmenter = PinyinSegmenter(validSyllables: lexicon.validSyllables)
        self.habitStore = habitStore
        self.predictor = PredictionEngine(lexicon: lexicon, habitStore: habitStore)
    }

    @discardableResult
    public func setLanguageMode(_ mode: InputLanguageMode, documentContextBefore: String?) -> EngineSnapshot {
        languageMode = mode
        resetPartialCompound()
        if composingText.isEmpty {
            return refreshPredictions(documentContextBefore: documentContextBefore)
        }
        return recomputeCandidates()
    }

    @discardableResult
    public func appendCharacter(_ char: String) -> EngineSnapshot {
        composingText.append(char)
        isShowingPredictions = false
        return recomputeCandidates()
    }

    @discardableResult
    public func appendPinyinSeparator() -> EngineSnapshot {
        guard languageMode == .chinese, !composingText.isEmpty, !composingText.hasSuffix("'") else {
            return currentSnapshot()
        }
        composingText.append("'")
        return recomputeCandidates()
    }

    @discardableResult
    public func deleteBackwardFromComposing(documentContextBefore: String?) -> EngineSnapshot {
        guard !composingText.isEmpty else {
            resetPartialCompound()
            return refreshPredictions(documentContextBefore: documentContextBefore)
        }
        // Snapshot the mistyped composing string before Backspace trims it so we can learn personal key-offset habits!
        let cleanNow = composingText.replacingOccurrences(of: "'", with: "").lowercased()
        if cleanNow.count >= 3 && (peakComposingBeforeDelete == nil || cleanNow.count > (peakComposingBeforeDelete?.count ?? 0)) {
            peakComposingBeforeDelete = cleanNow
            peakDeleteTimestamp = Date().timeIntervalSince1970
        }
        composingText.removeLast()
        if composingText.isEmpty {
            if let peak = peakComposingBeforeDelete, peak.count >= 3 {
                lastClearedRawCode = peak
                lastClearedTimestamp = Date().timeIntervalSince1970
            }
            peakComposingBeforeDelete = nil
            resetPartialCompound()
            return refreshPredictions(documentContextBefore: documentContextBefore)
        }
        return recomputeCandidates()
    }

    @discardableResult
    public func clearComposing(documentContextBefore: String?) -> EngineSnapshot {
        if composingText.count >= 3 {
            lastClearedRawCode = composingText.replacingOccurrences(of: "'", with: "").lowercased()
            lastClearedTimestamp = Date().timeIntervalSince1970
        }
        composingText = ""
        resetPartialCompound()
        return refreshPredictions(documentContextBefore: documentContextBefore)
    }

    public func commitCandidate(
        _ candidate: Candidate,
        documentContextBefore: String?
    ) -> (textToInsert: String, snapshot: EngineSnapshot) {
        let previous = lastCommittedToken ?? extractPreviousToken(from: documentContextBefore, isEnglish: languageMode == .english)
        let rawComposingBeforeCommit = composingText
        let top1BeforeCommit = currentCandidates.first?.text
        let pickedRank = currentCandidates.firstIndex(where: {
            $0.text == candidate.text && $0.consumedLength == candidate.consumedLength
        }) ?? 0

        let consumedSyllables: [String]
        if languageMode == .chinese && candidate.consumedLength > 0 {
            let prefixRaw = String(composingText.prefix(candidate.consumedLength))
            let seg = segmenter.segment(prefixRaw, scheme: KeyboardSettings.shared.pinyinScheme)
            consumedSyllables = seg.syllables
        } else {
            consumedSyllables = []
        }
        let consumedPinyinKey = consumedSyllables.isEmpty ? nil : consumedSyllables.joined(separator: " ")
        let wasPartialConsume = (candidate.consumedLength > 0 && candidate.consumedLength < composingText.count)

        if candidate.consumedLength > 0 && candidate.consumedLength <= composingText.count {
            composingText.removeFirst(candidate.consumedLength)
            while composingText.hasPrefix("'") { composingText.removeFirst() }
        } else if candidate.source != .prediction && candidate.source != .punctuation {
            composingText = ""
        }

        let isEnglishToken = (languageMode == .english) || candidate.source == .englishWord

        if !rawComposingBeforeCommit.isEmpty,
           pickedRank >= 1,
           let top1 = top1BeforeCommit,
           top1 != candidate.text,
           candidate.source != .prediction && candidate.source != .punctuation {
            TypingDiagnosticsStore.shared.recordRerankPick(
                code: rawComposingBeforeCommit,
                top1: top1,
                picked: candidate.text,
                rank: pickedRank,
                isEnglish: isEnglishToken
            )
        }

        // Auto-compound learning (自造词)
        if !isEnglishToken && !consumedSyllables.isEmpty {
            if wasPartialConsume {
                partialWordBuffer.append(candidate.text)
                partialPinyinBuffer.append(contentsOf: consumedSyllables)
            } else if !partialWordBuffer.isEmpty {
                let fullCompound = partialWordBuffer + candidate.text
                let fullPy = (partialPinyinBuffer + consumedSyllables).joined(separator: " ")
                if fullCompound.count >= 2 && fullCompound.count <= 6 {
                    habitStore.recordCommit(token: fullCompound, previousToken: previous, pinyinKey: fullPy, isEnglish: false)
                }
                resetPartialCompound()
            }
        } else {
            resetPartialCompound()
        }

        habitStore.recordCommit(
            token: candidate.text,
            previousToken: previous,
            pinyinKey: consumedPinyinKey,
            isEnglish: isEnglishToken
        )

        // Habit-based typo & key-offset learning: captures BOTH left-swipe clear AND Backspace-edited corrections!
        let nowTs = Date().timeIntervalSince1970
        let mistypedSource: String?
        if let cleared = lastClearedRawCode, (nowTs - lastClearedTimestamp) < 8.0 {
            mistypedSource = cleared
        } else if let peaked = peakComposingBeforeDelete, (nowTs - peakDeleteTimestamp) < 8.0 {
            mistypedSource = peaked
        } else {
            mistypedSource = nil
        }
        if !isEnglishToken,
           let mistyped = mistypedSource,
           candidate.text.count >= 2,
           let committedPy = consumedPinyinKey?.replacingOccurrences(of: " ", with: ""),
           abs(mistyped.count - committedPy.count) <= 2,
           mistyped != committedPy {
            habitStore.recordTypoCorrection(
                mistypedCode: mistyped,
                intendedWord: candidate.text,
                intendedPinyin: consumedPinyinKey
            )
            TypingDiagnosticsStore.shared.recordTypoRepair(
                mistypedCode: mistyped,
                intendedWord: candidate.text,
                intendedPinyin: consumedPinyinKey,
                isEnglish: isEnglishToken
            )
            lastClearedRawCode = nil
            peakComposingBeforeDelete = nil
        } else if composingText.isEmpty {
            peakComposingBeforeDelete = nil
        }

        lastCommittedToken = candidate.text

        var textOut = candidate.text
        if candidate.appendsTrailingSpace { textOut += " " }

        let updatedDocContext = (documentContextBefore ?? "") + textOut
        let nextSnapshot: EngineSnapshot
        if composingText.isEmpty {
            nextSnapshot = refreshPredictions(documentContextBefore: updatedDocContext)
        } else {
            nextSnapshot = recomputeCandidates()
        }
        return (textOut, nextSnapshot)
    }

    public func commitRawComposing(documentContextBefore: String?) -> (textToInsert: String, snapshot: EngineSnapshot) {
        let raw = composingText.replacingOccurrences(of: "'", with: "")
        composingText = ""
        resetPartialCompound()
        if !raw.isEmpty {
            let prev = lastCommittedToken ?? extractPreviousToken(from: documentContextBefore, isEnglish: true)
            habitStore.recordCommit(token: raw, previousToken: prev, isEnglish: true)
            lastCommittedToken = raw
        }
        let updatedDoc = (documentContextBefore ?? "") + raw
        let snap = refreshPredictions(documentContextBefore: updatedDoc)
        return (raw, snap)
    }

    @discardableResult
    public func notifyDirectInsertion(_ text: String, documentContextBefore: String?) -> EngineSnapshot {
        resetPartialCompound()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let prev = lastCommittedToken ?? extractPreviousToken(from: documentContextBefore, isEnglish: languageMode == .english)
            habitStore.recordCommit(token: trimmed, previousToken: prev, isEnglish: languageMode == .english)
            lastCommittedToken = trimmed
        }
        let updated = (documentContextBefore ?? "") + text
        return refreshPredictions(documentContextBefore: updated)
    }

    @discardableResult
    public func refreshPredictions(documentContextBefore: String?) -> EngineSnapshot {
        let predictions = predictor.predictNext(
            after: lastCommittedToken,
            documentContextBefore: documentContextBefore,
            mode: languageMode
        )
        currentCandidates = predictions
        isShowingPredictions = true
        return EngineSnapshot(composingDisplay: "", candidates: predictions, isShowingPredictions: true)
    }

    public func currentSnapshot() -> EngineSnapshot {
        let display: String
        if languageMode == .chinese && !composingText.isEmpty {
            display = segmenter.segment(composingText, scheme: KeyboardSettings.shared.pinyinScheme).displayText
        } else {
            display = composingText
        }
        return EngineSnapshot(composingDisplay: display, candidates: currentCandidates, isShowingPredictions: isShowingPredictions)
    }

    private func resetPartialCompound() {
        partialWordBuffer = ""
        partialPinyinBuffer.removeAll()
    }

    // MARK: - Candidate Generation

    private func recomputeCandidates() -> EngineSnapshot {
        return (languageMode == .english) ? computeEnglishCandidates() : computeChineseCandidates()
    }

    private func computeEnglishCandidates() -> EngineSnapshot {
        let raw = composingText
        let lower = raw.lowercased()
        let rawLen = raw.count

        var scored: [String: (display: String, score: Double)] = [:]

        // Hot tech/AI properly-cased terms ("ChatGPT", "Gemini", "token", "iPhone")
        for hot in lexicon.hotEnglishPrefixMatches(prefix: lower, limit: 4) {
            let isExact = hot.lowercased() == lower
            scored[hot.lowercased()] = (hot, isExact ? 36000.0 : 21000.0)
        }

        // Personal English words
        for item in habitStore.customEnglishMatches(prefix: lower, limit: 8) {
            let disp = lexicon.hotEnglishExact(for: item.word) ?? applyCasing(of: raw, to: item.word)
            let s = 26000.0 + item.score
            if (scored[item.word]?.score ?? 0) < s { scored[item.word] = (disp, s) }
        }

        // 10k English dictionary
        for item in lexicon.englishCompletions(prefix: lower, limit: 14) {
            let disp = lexicon.hotEnglishExact(for: item.word) ?? applyCasing(of: raw, to: item.word)
            let userBoost = habitStore.unigramBoost(for: item.word)
            let exactBonus = (item.word == lower) ? 5000.0 : 0.0
            let s = Double(item.frequency) + userBoost + exactBonus
            if (scored[item.word]?.score ?? 0) < s { scored[item.word] = (disp, s) }
        }

        // Typo correction (neighbor keys, transpositions, double letters)
        if scored.count < 5 {
            for fixed in TypoCorrector.suggestEnglishCorrections(for: lower, lexicon: lexicon, limit: 5) {
                let k = fixed.word.lowercased()
                let disp = lexicon.hotEnglishExact(for: k) ?? applyCasing(of: raw, to: fixed.word)
                let s = fixed.score + habitStore.unigramBoost(for: k)
                if (scored[k]?.score ?? 0) < s { scored[k] = (disp, s) }
            }
        }

        // System UITextChecker supplement
        if lower.count >= 2 && scored.count < 8 {
            let range = NSRange(location: 0, length: (lower as NSString).length)
            if let completions = textChecker.completions(forPartialWordRange: range, in: lower, language: "en_US") {
                for (idx, word) in completions.prefix(8).enumerated() {
                    let w = word.lowercased()
                    if scored[w] == nil {
                        scored[w] = (applyCasing(of: raw, to: word), Double(9500 - idx * 300))
                    }
                }
            }
        }

        // Context bigram boost
        if let prev = lastCommittedToken?.lowercased() {
            for bg in habitStore.predictedNextTokens(after: prev, isEnglish: true) where bg.next.hasPrefix(lower) {
                if let cur = scored[bg.next] {
                    scored[bg.next] = (cur.display, cur.score + bg.score * 1.5)
                }
            }
            for bg in lexicon.enBigramNexts(for: prev) where bg.next.hasPrefix(lower) {
                if let cur = scored[bg.next] {
                    scored[bg.next] = (cur.display, cur.score + Double(bg.weight) * 0.5)
                }
            }
        }

        let sortedWords = scored.values.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.display.count < rhs.display.count
        }

        let autoSpace = KeyboardSettings.shared.englishAutoSpaceEnabled
        var list: [Candidate] = []
        var seenDisplay = Set<String>()

        for (idx, preset) in CustomConfigStore.shared.matchingCustomPhrases(forCode: lower).prefix(4).enumerated() {
            if seenDisplay.insert(preset.text).inserted {
                list.append(Candidate(
                    text: preset.text,
                    consumedLength: rawLen,
                    source: .customPhrase,
                    score: 48000.0 - Double(idx * 100),
                    appendsTrailingSpace: false
                ))
            }
        }

        for item in sortedWords.prefix(16) {
            if seenDisplay.insert(item.display).inserted {
                list.append(Candidate(
                    text: item.display,
                    consumedLength: rawLen,
                    source: .englishWord,
                    score: item.score,
                    appendsTrailingSpace: autoSpace
                ))
            }
        }

        if !seenDisplay.contains(raw) {
            list.insert(Candidate(text: raw, consumedLength: rawLen, source: .rawInput, score: 5000, appendsTrailingSpace: autoSpace), at: min(1, list.count))
        }

        // Inject English semantic emoji/symbol (e.g. "smile" -> 😄, "percent" -> %)
        if let topText = list.first?.text {
            let emojis = lexicon.emojiSuggestions(for: topText)
            for (idx, em) in emojis.prefix(2).enumerated() where seenDisplay.insert(em).inserted {
                list.insert(Candidate(text: em, consumedLength: rawLen, source: .punctuation, score: 15000 - Double(idx * 10)), at: min(1 + idx, list.count))
            }
        }

        currentCandidates = list
        isShowingPredictions = false
        return EngineSnapshot(composingDisplay: raw, candidates: list, isShowingPredictions: false)
    }

    private func computeChineseCandidates() -> EngineSnapshot {
        let scheme = KeyboardSettings.shared.pinyinScheme
        let fuzzy = KeyboardSettings.shared.fuzzyPinyinEnabled
        let maxSegPaths = (composingText.count <= 9) ? 2 : 1
        let allSegs = segmenter.allTopSegmentations(composingText, scheme: scheme, maxPaths: maxSegPaths)
        guard let primarySeg = allSegs.first, !primarySeg.syllables.isEmpty else {
            return refreshPredictions(documentContextBefore: nil)
        }

        let syllables = primarySeg.syllables
        let cumLens = primarySeg.cumulativeRawLengths
        let totalRawLen = composingText.count
        let cleanRaw = composingText.replacingOccurrences(of: "'", with: "").lowercased()
        let isValidSinglePinyin = (syllables.count == 1 && primarySeg.isAllCompleteValid)

        var results: [Candidate] = []
        var seen = Set<String>()

        func appendCandidate(_ candidate: Candidate) {
            let key = "\(candidate.text)|\(candidate.consumedLength)"
            if seen.insert(key).inserted {
                results.append(candidate)
            }
        }

        let prevBigrams: [String: Double] = {
            guard let prev = lastCommittedToken else { return [:] }
            var map: [String: Double] = [:]
            for item in habitStore.predictedNextTokens(after: prev, isEnglish: false) {
                map[item.next] = item.score * 2.0
            }
            for item in lexicon.zhBigramNexts(for: prev) {
                map[item.next] = (map[item.next] ?? 0) + Double(item.weight) * 0.6
            }
            return map
        }()

        // 0. Custom preset phrases (预设词) & Habit-learned personal typo corrections (个人习惯纠错)
        for (idx, preset) in CustomConfigStore.shared.matchingCustomPhrases(forCode: cleanRaw).prefix(5).enumerated() {
            let isExact = preset.code.lowercased() == cleanRaw
            if !isExact && cleanRaw.count < 2 { continue }
            appendCandidate(Candidate(
                text: preset.text,
                consumedLength: totalRawLen,
                source: .customPhrase,
                score: isExact ? 950_000.0 - Double(idx * 100) : 115_000.0 - Double(idx * 100)
            ))
        }
        for (idx, learned) in habitStore.learnedTypoCorrections(for: cleanRaw).prefix(2).enumerated() {
            appendCandidate(Candidate(
                text: learned.word,
                consumedLength: totalRawLen,
                source: .pinyinPhrase,
                score: 760_000.0 + learned.score - Double(idx * 5000)
            ))
        }

        var foundExactPhrase = false
        var bestExactPhraseFreq = 0
        var foundMixedChinesePhrase = false

        // 1. Evaluate ALL Top-K segmentations (fixes `changan -> 长按/长安`, `fangan -> 方案`, `xian -> 西安`!)
        for (pathIdx, seg) in allSegs.enumerated() where seg.syllables.count >= 2 {
            let fullKey = seg.syllables.joined(separator: " ")
            // When user typed a valid single syllable (e.g. `jie`, `xie`, `kuai`), do NOT let an alternate
            // 2-syllable split (`ji'e` 饥饿, `xi'e` 西鄂, `ku'ai` 酷爱) outrank the top single characters (`接`, `写`, `快`)!
            let isAltSplitOfSingleSyllable = isValidSinglePinyin && pathIdx > 0

            // 1a. Personal learned phrases (自造词)
            for (idx, custom) in habitStore.customWords(forPinyinKey: fullKey).enumerated() {
                if !isAltSplitOfSingleSyllable {
                    foundExactPhrase = true
                    bestExactPhraseFreq = max(bestExactPhraseFreq, 200_000)
                }
                let baseScore = isAltSplitOfSingleSyllable ? 174_000.0 : 720_000.0
                let score = baseScore - Double(idx * 5000) + habitStore.unigramBoost(for: custom) * 80.0 + (prevBigrams[custom] ?? 0)
                appendCandidate(Candidate(text: custom, consumedLength: totalRawLen, source: .pinyinPhrase, score: score))
            }

            // 1b. Exact & fuzzy phrase lookup in lexicon (skip Tier-2 ext for alt splits of valid single syllables)
            let keysToCheck = (pathIdx == 0) ? expandedPhraseKeys(syllables: seg.syllables, fuzzy: fuzzy) : [fullKey]
            for (kIdx, key) in keysToCheck.enumerated() {
                if let entries = lexicon.words(forPinyin: key, includeExtended: !isAltSplitOfSingleSyllable) {
                    if kIdx == 0 && !isAltSplitOfSingleSyllable {
                        foundExactPhrase = true
                        bestExactPhraseFreq = max(bestExactPhraseFreq, entries.first?.frequency ?? 0)
                    }
                    let fuzzyPenalty = (kIdx == 0) ? 0.0 : 40_000.0
                    for entry in entries {
                        let boost = habitStore.unigramBoost(for: entry.word) * 80.0 + (prevBigrams[entry.word] ?? 0)
                        let candScore: Double
                        if isAltSplitOfSingleSyllable {
                            candScore = 170_000.0 + min(Double(entry.frequency), 260_000.0) * 0.025 + min(boost, 6_000.0)
                        } else {
                            candScore = 360_000.0 - fuzzyPenalty + min(Double(entry.frequency), 260_000.0) + boost
                        }
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: candScore
                        ))
                    }
                }
            }
        }

        // 1c. Mixed full+initial & abbreviated initial match:
        // Handles `henduoc` -> 很多次/很多词, `woxiangd` -> 我想打/我想的/我想到, `weishenm` -> 为什么,
        // `jt` -> 今天, AND soft high-frequency `ci <-> chi` recovery (`cifan` -> 吃饭)!
        if syllables.count >= 2 && syllables.count <= 4 {
            let mixedMatches = lexicon.wordsMatchingMixedSyllables(syllables, allowSoftRetroflex: true)
            for item in mixedMatches.prefix(10) {
                let entry = item.entry
                if item.isExactPrefix {
                    foundMixedChinesePhrase = true
                    let boost = habitStore.unigramBoost(for: entry.word) * 65.0 + (prevBigrams[entry.word] ?? 0)
                    let base: Double = primarySeg.isAllCompleteValid ? 240_000.0 : 320_000.0
                    appendCandidate(Candidate(
                        text: entry.word,
                        consumedLength: totalRawLen,
                        source: .pinyinPhrase,
                        score: base + min(Double(entry.frequency), 220_000.0) * 0.72 + boost
                    ))
                } else {
                    // Soft c/ch, s/sh, z/zh recovery (e.g. `cifan` -> 吃饭 422k vs 此番 31k; `haoci` -> 好吃; `cibao` -> 吃饱!)
                    let isDominantRetroflex = (!foundExactPhrase) || (entry.frequency >= max(85_000, bestExactPhraseFreq * 3))
                    if isDominantRetroflex {
                        foundMixedChinesePhrase = true
                        let boost = habitStore.unigramBoost(for: entry.word) * 65.0 + (prevBigrams[entry.word] ?? 0)
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: 315_000.0 + min(Double(entry.frequency), 260_000.0) * 0.85 + boost
                        ))
                    }
                }
            }
        }

        // 1d. Greedy DP sentence assembly for complete valid syllables OR valid prefix + partial tail initial!
        // (Fixes `woxiangd -> 我想打/我想的`, `henduoc -> 很多次/很多词`, `jintianwoxiangd -> 今天我想打`,
        //  while still rejecting non-pinyin English like `chatgpt` and `token`!)
        if primarySeg.isAllCompleteValid && syllables.count >= 2 {
            if let assembled = assembleSentence(syllables: syllables) {
                appendCandidate(Candidate(
                    text: assembled,
                    consumedLength: totalRawLen,
                    source: .pinyinSentence,
                    score: foundExactPhrase ? 260_000.0 : 340_000.0
                ))
            }
        } else if syllables.count >= 2 {
            let prefixSyllables = Array(syllables.dropLast())
            let tail = syllables.last ?? ""
            if prefixSyllables.allSatisfy({ lexicon.validSyllables.contains($0) }) && !tail.isEmpty {
                let tailOptions = assemblePartialTailSentences(prefixSyllables: prefixSyllables, tailPrefix: tail)
                for (idx, assembled) in tailOptions.enumerated() {
                    foundMixedChinesePhrase = true
                    appendCandidate(Candidate(
                        text: assembled,
                        consumedLength: totalRawLen,
                        source: .pinyinSentence,
                        score: 295_000.0 - Double(idx * 12_000)
                    ))
                }
            }
        }

        // 1e. Prefix sub-phrases (consuming first k syllables, up to 5-char titles like 星露谷物语 / 黑神话悟空)
        if syllables.count >= 3 {
            for prefixCount in stride(from: min(syllables.count - 1, 5), through: 2, by: -1) {
                let subSyls = Array(syllables.prefix(prefixCount))
                guard subSyls.allSatisfy({ lexicon.validSyllables.contains($0) }) else { continue }
                let subKey = subSyls.joined(separator: " ")
                let consumed = cumLens[prefixCount - 1]
                if let entries = lexicon.words(forPinyin: subKey) {
                    for entry in entries.prefix(3) {
                        let boost = habitStore.unigramBoost(for: entry.word) * 50.0 + (prevBigrams[entry.word] ?? 0)
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: consumed,
                            source: .pinyinPhrase,
                            score: 155_000.0 + Double(prefixCount * 10_000) + min(Double(entry.frequency), 100_000.0) * 0.4 + boost
                        ))
                    }
                }
            }
        }

        // 2. Fast, smart Pinyin Typo Correction:
        // - Skips high-frequency exact phrases (`benzhong -> 笨重` stays #1),
        // - Still recovers broken vowel drops (`weshenm -> 为什么`) & low-freq flat/retroflex slips (`cifan -> 吃饭`)!
        var foundTypoCorrection = false
        if !scheme.isShuangpin && !isValidSinglePinyin && (!foundExactPhrase || bestExactPhraseFreq < 60_000) {
            let corrections = TypoCorrector.suggestPinyinCorrections(
                for: composingText,
                segmenter: segmenter,
                lexicon: lexicon,
                habitStore: habitStore
            )
            let baseCap = primarySeg.isAllCompleteValid ? 390_000.0 : 410_000.0
            for (idx, corr) in corrections.enumerated() {
                foundTypoCorrection = true
                let score = min(baseCap, 220_000.0 + max(0, corr.score)) - Double(idx * 8000)
                appendCandidate(Candidate(
                    text: corr.word,
                    consumedLength: totalRawLen,
                    source: .pinyinPhrase,
                    score: score
                ))
            }

            // 2b. Multi-typo long-sentence DP repair (`woxianhzjidao` -> 我想知道) using personal key-offset habits!
            if !primarySeg.isAllCompleteValid && !foundMixedChinesePhrase && cleanRaw.count >= 5 && cleanRaw.count <= 24 {
                if let repairedSyls = TypoCorrector.recoverMultiTypoSentenceSyllables(
                    for: cleanRaw,
                    lexicon: lexicon,
                    habitStore: habitStore
                ) {
                    let fullRepairedKey = repairedSyls.joined(separator: " ")
                    if let exactRepaired = lexicon.words(forPinyin: fullRepairedKey)?.first {
                        foundTypoCorrection = true
                        appendCandidate(Candidate(
                            text: exactRepaired.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: 395_000.0
                        ))
                    } else if let assembledRepaired = assembleSentence(syllables: repairedSyls) {
                        foundTypoCorrection = true
                        appendCandidate(Candidate(
                            text: assembledRepaired,
                            consumedLength: totalRawLen,
                            source: .pinyinSentence,
                            score: 385_000.0
                        ))
                    }
                }
            }
        }

        // 3. Single-character candidates for the first syllable
        let firstSyllable = syllables[0]
        let firstConsumed = cumLens.first ?? totalRawLen
        // High-frequency priority for consonant initials (`l -> 了`, `d -> 的`, `w -> 我`, `n -> 你`, `s -> 是`...)
        if !lexicon.validSyllables.contains(firstSyllable),
           let priorityChars = Self.singleInitialTopChars[firstSyllable] {
            for (charIdx, ch) in priorityChars.enumerated() {
                let baseScore = 205_000.0 - Double(charIdx * 2400)
                let boost = habitStore.unigramBoost(for: ch) * 65.0 + (prevBigrams[ch] ?? 0)
                appendCandidate(Candidate(
                    text: ch,
                    consumedLength: firstConsumed,
                    source: .pinyinSingle,
                    score: baseScore + boost
                ))
            }
        }
        let firstSyllableCandidates = candidateSyllables(for: firstSyllable, fuzzy: fuzzy)

        for (sylIdx, syl) in firstSyllableCandidates.enumerated() {
            if let chars = lexicon.singleChars[syl] {
                let exactPenalty = (syl == firstSyllable) ? 0.0 : Double((sylIdx + 1) * 20_000)
                for (charIdx, ch) in chars.prefix(36).enumerated() {
                    let baseScore = 180_000.0 - exactPenalty - Double(charIdx * 2000)
                    let boost = habitStore.unigramBoost(for: ch) * 65.0 + (prevBigrams[ch] ?? 0)
                    appendCandidate(Candidate(
                        text: ch,
                        consumedLength: firstConsumed,
                        source: .pinyinSingle,
                        score: baseScore + boost
                    ))
                }
            }
        }

        // 4. Smart Hot English & Tech Words in Chinese mode!
        // - If `cleanRaw` is NOT a valid 1-syllable Chinese pinyin (like `chatgpt`, `gemini`, `token`, `wifi`, `iphone`, `api`, `bug`),
        //   hot English/tech words rank RIGHT AT #1 (450k)!
        // - If `cleanRaw` IS a valid 1-syllable Chinese pinyin (like `ge`, `an`, `he`, `me`), Chinese chars (`个`, `按`, `和`) stay #1!
        let looksLikeEnglish = !primarySeg.isAllCompleteValid && !foundExactPhrase && !foundMixedChinesePhrase
        if cleanRaw.count >= 2 {
            // 4a. Curated hot tech/AI words (`ChatGPT`, `Gemini`, `DeepSeek`, `token`, `iPhone`, `iOS`, `WiFi`...)
            for (idx, hot) in lexicon.hotEnglishPrefixMatches(prefix: cleanRaw, limit: 3).enumerated() {
                let isExact = hot.lowercased() == cleanRaw
                let score: Double
                if !isValidSinglePinyin && (isExact || (looksLikeEnglish && cleanRaw.count >= 3)) {
                    let prefixBase = (cleanRaw.count >= 4) ? 410_000.0 : 380_000.0
                    score = isExact ? 520_000.0 : prefixBase - Double(idx * 10_000)
                } else {
                    score = isExact ? 115_000.0 : 75_000.0 - Double(idx * 5000)
                }
                appendCandidate(Candidate(text: hot, consumedLength: totalRawLen, source: .englishWord, score: score))
            }

            // 4b. General 20k English words + System UITextChecker fallback (handles `antigravity` or ANY English word in CN mode!)
            if !isValidSinglePinyin && cleanRaw.count >= 3 {
                var matchedEnglish = false
                for (idx, item) in lexicon.englishCompletions(prefix: cleanRaw, limit: 2).enumerated() {
                    let isExact = item.word == cleanRaw
                    if isExact { matchedEnglish = true }
                    let display = lexicon.hotEnglishExact(for: item.word) ?? applyCasing(of: cleanRaw, to: item.word)
                    let score: Double
                    if isExact && looksLikeEnglish {
                        score = 460_000.0 - Double(idx * 5000)
                    } else if isExact {
                        score = 135_000.0
                    } else if looksLikeEnglish && cleanRaw.count >= 4 {
                        score = 260_000.0 - Double(idx * 8000)
                    } else {
                        score = 70_000.0 - Double(idx * 5000)
                    }
                    appendCandidate(Candidate(text: display, consumedLength: totalRawLen, source: .englishWord, score: score))
                }
                // Personal learned English words in Chinese mode
                for item in habitStore.customEnglishMatches(prefix: cleanRaw, limit: 2) {
                    let isExact = item.word == cleanRaw
                    if isExact { matchedEnglish = true }
                    let score = (isExact && looksLikeEnglish) ? 490_000.0 : 280_000.0
                    appendCandidate(Candidate(text: item.word, consumedLength: totalRawLen, source: .englishWord, score: score))
                }
                // Long non-dictionary Latin strings stay below repaired Chinese typo hits (`taichabg`/`sobgde`/`jaiyige`)
                if !matchedEnglish && looksLikeEnglish && cleanRaw.count >= 6 {
                    let rawFallbackScore: Double = foundTypoCorrection ? 195_000.0 : 250_000.0
                    appendCandidate(Candidate(text: cleanRaw, consumedLength: totalRawLen, source: .englishWord, score: rawFallbackScore))
                }
            }
        }

        // 5. Raw Latin fallback
        appendCandidate(Candidate(text: cleanRaw, consumedLength: totalRawLen, source: .rawInput, score: 100.0))

        results.sort { $0.score > $1.score }
        if results.count > 40 {
            results = Array(results.prefix(40))
        }

        // 6. Semantic Emoji & Symbol injection (e.g. 打「笑」出 😂😄, 打「百分比」出 %, 打「狗头」出 🐶)
        var emojiInjected: [Candidate] = []
        var emojiSeen = Set<String>()
        for cand in results.prefix(3) where cand.consumedLength == totalRawLen {
            for em in lexicon.emojiSuggestions(for: cand.text).prefix(2) {
                if emojiSeen.insert(em).inserted && !results.contains(where: { $0.text == em }) {
                    emojiInjected.append(Candidate(text: em, consumedLength: totalRawLen, source: .punctuation, score: cand.score - 1))
                }
            }
            if emojiInjected.count >= 2 { break }
        }
        if !emojiInjected.isEmpty {
            let insertPos = min(2, results.count)
            results.insert(contentsOf: emojiInjected, at: insertPos)
        }

        currentCandidates = results
        isShowingPredictions = false
        return EngineSnapshot(composingDisplay: primarySeg.displayText, candidates: results, isShowingPredictions: false)
    }

    private func candidateSyllables(for syllable: String, fuzzy: Bool) -> [String] {
        var result: [String] = []
        if lexicon.validSyllables.contains(syllable) {
            result.append(syllable)
            if fuzzy {
                for v in segmenter.fuzzyVariants(for: syllable) where !result.contains(v) {
                    result.append(v)
                }
            }
        }
        if result.isEmpty {
            result.append(contentsOf: lexicon.syllablesWithPrefix(syllable, limit: 6))
        }
        return result
    }

    private func expandedPhraseKeys(syllables: [String], fuzzy: Bool) -> [String] {
        let baseKey = syllables.joined(separator: " ")
        guard fuzzy && syllables.count <= 3 else { return [baseKey] }

        var keys: [String] = [baseKey]
        let perPos = syllables.map { Array(segmenter.fuzzyVariants(for: $0).prefix(3)) }
        func build(_ idx: Int, current: [String]) {
            if keys.count >= 12 { return }
            if idx == perPos.count {
                let joined = current.joined(separator: " ")
                if !keys.contains(joined) { keys.append(joined) }
                return
            }
            for variant in perPos[idx] {
                build(idx + 1, current: current + [variant])
            }
        }
        build(0, current: [])
        return keys
    }

    private func matchesPrefixSyllables(candidatePinyin: String, typedSyllables: [String]) -> Bool {
        let parts = candidatePinyin.split(separator: " ").map { String($0) }
        guard parts.count == typedSyllables.count else { return false }
        for (cand, typed) in zip(parts, typedSyllables) {
            if !cand.hasPrefix(typed) { return false }
        }
        return true
    }

    /// Assembles sentences where the leading syllables are valid full pinyin and the final syllable
    /// is a partial initial/prefix (e.g. `wo xiang d` -> 我想的/我想打/我想到, `hen duo c` -> 很多次/很多词).
    private func assemblePartialTailSentences(prefixSyllables: [String], tailPrefix: String) -> [String] {
        let matchingTailSyls = lexicon.syllablesWithPrefix(tailPrefix, limit: 8)
        guard !matchingTailSyls.isEmpty else { return [] }

        let prefixText: String
        if prefixSyllables.count == 1 {
            guard let ch = lexicon.singleChars[prefixSyllables[0]]?.first else { return [] }
            prefixText = ch
        } else {
            let fullPrefixKey = prefixSyllables.joined(separator: " ")
            if let exactPrefix = lexicon.words(forPinyin: fullPrefixKey)?.first?.word {
                prefixText = exactPrefix
            } else if let assembled = assembleSentence(syllables: prefixSyllables) {
                prefixText = assembled
            } else {
                return []
            }
        }

        // Gather candidate tail characters matching `tailPrefix` (e.g. "d" -> 的/打/到/都, "c" -> 词/次/吃/才)
        var tailCharScores: [String: Double] = [:]
        let tailBigramKeys = [String(prefixText.suffix(2)), String(prefixText.suffix(1))]
        var bigramWeights: [String: Double] = [:]
        for k in tailBigramKeys where !k.isEmpty {
            for bg in habitStore.predictedNextTokens(after: k, isEnglish: false) {
                if let firstCh = bg.next.first {
                    let s = String(firstCh)
                    bigramWeights[s] = max(bigramWeights[s] ?? 0, bg.score * 3.0 + 40_000.0)
                }
            }
            for bg in lexicon.zhBigramNexts(for: k) {
                if let firstCh = bg.next.first {
                    let s = String(firstCh)
                    bigramWeights[s] = max(bigramWeights[s] ?? 0, Double(bg.weight) * 3.5)
                }
            }
        }

        if let priorityTail = Self.singleInitialTopChars[tailPrefix] {
            for (pIdx, ch) in priorityTail.prefix(6).enumerated() {
                let base = 28_000.0 - Double(pIdx * 1800)
                let bgBonus = bigramWeights[ch] ?? 0
                let habitBonus = habitStore.unigramBoost(for: ch) * 20.0
                tailCharScores[ch] = base + bgBonus + habitBonus
            }
        }

        for (sylIdx, syl) in matchingTailSyls.enumerated() {
            guard let chars = lexicon.singleChars[syl] else { continue }
            for (cIdx, ch) in chars.prefix(3).enumerated() {
                let base = 20_000.0 - Double(sylIdx * 1200) - Double(cIdx * 2500)
                let bgBonus = bigramWeights[ch] ?? 0
                let habitBonus = habitStore.unigramBoost(for: ch) * 20.0
                let total = base + bgBonus + habitBonus
                if (tailCharScores[ch] ?? -1) < total {
                    tailCharScores[ch] = total
                }
            }
        }

        let topChars = tailCharScores.sorted { $0.value > $1.value }.prefix(3).map { $0.key }
        return topChars.map { prefixText + $0 }
    }

    private func assembleSentence(syllables: [String]) -> String? {
        guard syllables.count >= 2 else { return nil }
        var output = ""
        var i = 0
        while i < syllables.count {
            var matched = false
            let maxSpan = min(6, syllables.count - i)
            if maxSpan >= 2 {
                for span in stride(from: maxSpan, through: 2, by: -1) {
                    let key = syllables[i..<(i + span)].joined(separator: " ")
                    if let firstWord = lexicon.words(forPinyin: key)?.first?.word {
                        output.append(firstWord)
                        i += span
                        matched = true
                        break
                    }
                }
            }
            if !matched {
                // Local 2-syllable typo recovery inside long sentences (e.g. `dia`+`san` -> 第三, `zhang`+`ru` -> 张图)
                if i + 1 < syllables.count,
                   let recovered = TypoCorrector.correctTwoSyllableWindow(
                       syllables[i],
                       syllables[i + 1],
                       lexicon: lexicon,
                       habitStore: habitStore
                   ) {
                    output.append(recovered)
                    i += 2
                    continue
                }
                let syl = syllables[i]
                if let ch = lexicon.singleChars[syl]?.first {
                    output.append(ch)
                } else {
                    return nil
                }
                i += 1
            }
        }
        return output.isEmpty ? nil : output
    }

    private func applyCasing(of typed: String, to word: String) -> String {
        guard !typed.isEmpty else { return word }
        let letters = typed.filter { $0.isLetter }
        if letters.count >= 2 && letters.allSatisfy({ $0.isUppercase }) {
            return word.uppercased()
        }
        if let first = typed.first, first.isUppercase {
            return word.prefix(1).uppercased() + word.dropFirst()
        }
        return word
    }

    private func extractPreviousToken(from context: String?, isEnglish: Bool) -> String? {
        guard let ctx = context?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty else { return nil }
        if isEnglish {
            return ctx.split(whereSeparator: { $0.isWhitespace }).last.map { String($0) }
        } else {
            return String(ctx.suffix(2))
        }
    }
}
