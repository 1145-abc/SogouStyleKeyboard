import Foundation
import UIKit

public struct EngineSnapshot {
    public let composingDisplay: String
    public let candidates: [Candidate]
    public let isShowingPredictions: Bool
}

/// Unified Chinese (Full Pinyin / Shuangpin + 36k lexicon + typo correction + auto-compounding learning)
/// and English (10k lexicon + UITextChecker + typo correction + bigram prediction) engine.
public final class InputEngine {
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

    // Tracks multi-step partial commits within one composing session to auto-learn new user words (自造词)
    private var partialWordBuffer: String = ""
    private var partialPinyinBuffer: [String] = []

    public var isComposing: Bool {
        !composingText.isEmpty
    }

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
        composingText.removeLast()
        if composingText.isEmpty {
            resetPartialCompound()
            return refreshPredictions(documentContextBefore: documentContextBefore)
        }
        return recomputeCandidates()
    }

    @discardableResult
    public func clearComposing(documentContextBefore: String?) -> EngineSnapshot {
        composingText = ""
        resetPartialCompound()
        return refreshPredictions(documentContextBefore: documentContextBefore)
    }

    /// Commits a candidate, records unigram/bigram habits AND auto-learns new multi-char Chinese compounds (自造词).
    public func commitCandidate(
        _ candidate: Candidate,
        documentContextBefore: String?
    ) -> (textToInsert: String, snapshot: EngineSnapshot) {
        let previous = lastCommittedToken ?? extractPreviousToken(from: documentContextBefore, isEnglish: languageMode == .english)

        // Capture pinyin syllables for this committed piece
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

        // Update composing buffer
        if candidate.consumedLength > 0 && candidate.consumedLength <= composingText.count {
            composingText.removeFirst(candidate.consumedLength)
            while composingText.hasPrefix("'") {
                composingText.removeFirst()
            }
        } else if candidate.source != .prediction && candidate.source != .punctuation {
            composingText = ""
        }

        let isEnglishToken = (languageMode == .english) || candidate.source == .englishWord

        // Auto-compound learning (自造词): if user builds a multi-char word across partial picks, learn the full phrase!
        if !isEnglishToken && !consumedSyllables.isEmpty {
            if wasPartialConsume {
                partialWordBuffer.append(candidate.text)
                partialPinyinBuffer.append(contentsOf: consumedSyllables)
            } else if !partialWordBuffer.isEmpty {
                let fullCompound = partialWordBuffer + candidate.text
                let fullPy = (partialPinyinBuffer + consumedSyllables).joined(separator: " ")
                if fullCompound.count >= 2 && fullCompound.count <= 6 {
                    habitStore.recordCommit(
                        token: fullCompound,
                        previousToken: previous,
                        pinyinKey: fullPy,
                        isEnglish: false
                    )
                }
                resetPartialCompound()
            }
        } else {
            resetPartialCompound()
        }

        // Record unigram & bigram learning
        habitStore.recordCommit(
            token: candidate.text,
            previousToken: previous,
            pinyinKey: consumedPinyinKey,
            isEnglish: isEnglishToken
        )
        lastCommittedToken = candidate.text

        var textOut = candidate.text
        if candidate.appendsTrailingSpace {
            textOut += " "
        }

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
        return EngineSnapshot(
            composingDisplay: "",
            candidates: predictions,
            isShowingPredictions: true
        )
    }

    public func currentSnapshot() -> EngineSnapshot {
        let display: String
        if languageMode == .chinese && !composingText.isEmpty {
            display = segmenter.segment(composingText, scheme: KeyboardSettings.shared.pinyinScheme).displayText
        } else {
            display = composingText
        }
        return EngineSnapshot(
            composingDisplay: display,
            candidates: currentCandidates,
            isShowingPredictions: isShowingPredictions
        )
    }

    private func resetPartialCompound() {
        partialWordBuffer = ""
        partialPinyinBuffer.removeAll()
    }

    // MARK: - Candidate Generation

    private func recomputeCandidates() -> EngineSnapshot {
        if languageMode == .english {
            return computeEnglishCandidates()
        } else {
            return computeChineseCandidates()
        }
    }

    private func computeEnglishCandidates() -> EngineSnapshot {
        let raw = composingText
        let lower = raw.lowercased()
        let rawLen = raw.count

        var scored: [String: Double] = [:]

        // 1. Personal English words
        for item in habitStore.customEnglishMatches(prefix: lower, limit: 8) {
            scored[item.word] = max(scored[item.word] ?? 0, 26000.0 + item.score)
        }

        // 2. Built-in 10,000+ English frequency dictionary (O(log N) binary search)
        for item in lexicon.englishCompletions(prefix: lower, limit: 14) {
            let userBoost = habitStore.unigramBoost(for: item.word)
            let exactBonus = (item.word == lower) ? 4500.0 : 0.0
            let score = Double(item.frequency) + userBoost + exactBonus
            scored[item.word] = max(scored[item.word] ?? 0, score)
        }

        // 3. Built-in fast English Typo Corrector (transpositions / neighbor swaps / double letters)
        if scored.count < 5 {
            for fixed in TypoCorrector.suggestEnglishCorrections(for: lower, lexicon: lexicon, limit: 5) {
                let score = fixed.score + habitStore.unigramBoost(for: fixed.word)
                scored[fixed.word] = max(scored[fixed.word] ?? 0, score)
            }
        }

        // 4. System UITextChecker completion & spelling supplement
        if lower.count >= 2 && scored.count < 8 {
            let range = NSRange(location: 0, length: (lower as NSString).length)
            if let completions = textChecker.completions(forPartialWordRange: range, in: lower, language: "en_US") {
                for (idx, word) in completions.prefix(8).enumerated() {
                    let w = word.lowercased()
                    if scored[w] == nil {
                        scored[w] = Double(9500 - idx * 300)
                    }
                }
            }
            if scored.count < 4, let guesses = textChecker.guesses(forWordRange: range, in: lower, language: "en_US") {
                for (idx, guess) in guesses.prefix(4).enumerated() {
                    let g = guess.lowercased()
                    if scored[g] == nil {
                        scored[g] = Double(8200 - idx * 300)
                    }
                }
            }
        }

        // 5. Context bigram boost from previous English word
        if let prev = lastCommittedToken?.lowercased() {
            for bg in habitStore.predictedNextTokens(after: prev, isEnglish: true) where bg.next.hasPrefix(lower) {
                scored[bg.next] = (scored[bg.next] ?? 10000) + bg.score * 1.5
            }
            for bg in lexicon.enBigramNexts(for: prev) where bg.next.hasPrefix(lower) {
                scored[bg.next] = (scored[bg.next] ?? 10000) + Double(bg.weight) * 0.5
            }
        }

        let sortedWords = scored.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key.count < rhs.key.count
        }

        let autoSpace = KeyboardSettings.shared.englishAutoSpaceEnabled
        var list: [Candidate] = []
        var seenDisplay = Set<String>()

        // 0. User-configured custom preset phrases
        for (idx, preset) in CustomConfigStore.shared.matchingCustomPhrases(forCode: lower).prefix(4).enumerated() {
            let isExact = preset.code.lowercased() == lower
            if seenDisplay.insert(preset.text).inserted {
                list.append(Candidate(
                    text: preset.text,
                    consumedLength: rawLen,
                    source: .customPhrase,
                    score: isExact ? 42000.0 - Double(idx * 100) : 18000.0 - Double(idx * 100),
                    appendsTrailingSpace: false
                ))
            }
        }

        for (word, score) in sortedWords.prefix(16) {
            let cased = applyCasing(of: raw, to: word)
            if seenDisplay.insert(cased).inserted {
                list.append(Candidate(
                    text: cased,
                    consumedLength: rawLen,
                    source: .englishWord,
                    score: score,
                    appendsTrailingSpace: autoSpace
                ))
            }
        }

        if !seenDisplay.contains(raw) {
            let insertIdx = min(1, list.count)
            list.insert(Candidate(
                text: raw,
                consumedLength: rawLen,
                source: .rawInput,
                score: 5000,
                appendsTrailingSpace: autoSpace
            ), at: insertIdx)
        }

        currentCandidates = list
        isShowingPredictions = false
        return EngineSnapshot(
            composingDisplay: raw,
            candidates: list,
            isShowingPredictions: false
        )
    }

    private func computeChineseCandidates() -> EngineSnapshot {
        let scheme = KeyboardSettings.shared.pinyinScheme
        let fuzzy = KeyboardSettings.shared.fuzzyPinyinEnabled
        let seg = segmenter.segment(composingText, scheme: scheme)
        let syllables = seg.syllables
        let cumLens = seg.cumulativeRawLengths
        let totalRawLen = composingText.count

        guard !syllables.isEmpty else {
            return refreshPredictions(documentContextBefore: nil)
        }

        var results: [Candidate] = []
        var seen = Set<String>()

        func appendCandidate(_ candidate: Candidate) {
            let key = "\(candidate.text)|\(candidate.consumedLength)"
            if seen.insert(key).inserted {
                results.append(candidate)
            }
        }

        let prevToken = lastCommittedToken
        let prevBigrams: [String: Double] = {
            guard let prev = prevToken else { return [:] }
            var map: [String: Double] = [:]
            for item in habitStore.predictedNextTokens(after: prev, isEnglish: false) {
                map[item.next] = item.score * 2.0
            }
            for item in lexicon.zhBigramNexts(for: prev) {
                map[item.next] = (map[item.next] ?? 0) + Double(item.weight) * 0.6
            }
            return map
        }()

        // 0. User-configured custom preset phrases (预设词)
        let cleanRaw = composingText.replacingOccurrences(of: "'", with: "").lowercased()
        for (idx, preset) in CustomConfigStore.shared.matchingCustomPhrases(forCode: cleanRaw).prefix(5).enumerated() {
            let isExact = preset.code.lowercased() == cleanRaw
            appendCandidate(Candidate(
                text: preset.text,
                consumedLength: totalRawLen,
                source: .customPhrase,
                score: isExact ? 900_000.0 - Double(idx * 100) : 220_000.0 - Double(idx * 100)
            ))
        }

        var foundExactPhrase = false

        // 1. Full sequence exact & fuzzy phrase matches from 36k lexicon + personal learned words
        if syllables.count >= 2 {
            let fullKey = syllables.joined(separator: " ")

            // 1a. Personal learned phrases (自造词 & 高频自选词)
            for (idx, custom) in habitStore.customWords(forPinyinKey: fullKey).enumerated() {
                foundExactPhrase = true
                let score = 680_000.0 - Double(idx * 5000) + habitStore.unigramBoost(for: custom) * 80.0 + (prevBigrams[custom] ?? 0)
                appendCandidate(Candidate(text: custom, consumedLength: totalRawLen, source: .pinyinPhrase, score: score))
            }

            // 1b. Exact & fuzzy phrase lookup in 36k dictionary
            let keysToCheck = expandedPhraseKeys(syllables: syllables, fuzzy: fuzzy)
            for (kIdx, key) in keysToCheck.enumerated() {
                if let entries = lexicon.words(forPinyin: key) {
                    if kIdx == 0 { foundExactPhrase = true }
                    let fuzzyPenalty = (kIdx == 0) ? 0.0 : 40_000.0
                    for entry in entries {
                        let boost = habitStore.unigramBoost(for: entry.word) * 80.0 + (prevBigrams[entry.word] ?? 0)
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: 300_000.0 - fuzzyPenalty + min(Double(entry.frequency), 250_000.0) + boost
                        ))
                    }
                }
            }

            // 1c. Abbreviated initial match (简拼: "jt" -> 今天, "nh" -> 你好, "tq" -> 天气)
            let initials = syllables.compactMap { $0.first }.map { String($0) }.joined()
            if initials.count == syllables.count {
                for entry in lexicon.words(forInitials: initials).prefix(8) {
                    if matchesPrefixSyllables(candidatePinyin: entry.pinyin, typedSyllables: syllables) {
                        let boost = habitStore.unigramBoost(for: entry.word) * 60.0 + (prevBigrams[entry.word] ?? 0)
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: 210_000.0 + min(Double(entry.frequency), 150_000.0) * 0.6 + boost
                        ))
                    }
                }
            }

            // 1d. Greedy DP sentence assembly for longer sentences (e.g. "jintiantianqizhenhao")
            if let assembled = assembleSentence(syllables: syllables) {
                appendCandidate(Candidate(
                    text: assembled,
                    consumedLength: totalRawLen,
                    source: .pinyinSentence,
                    score: foundExactPhrase ? 260_000.0 : 340_000.0
                ))
            }

            // 1e. Prefix sub-phrases (consuming first k syllables)
            if syllables.count >= 3 {
                for prefixCount in stride(from: min(syllables.count - 1, 4), through: 2, by: -1) {
                    let subKey = syllables.prefix(prefixCount).joined(separator: " ")
                    let consumed = cumLens[prefixCount - 1]
                    if let entries = lexicon.words(forPinyin: subKey) {
                        for entry in entries.prefix(3) {
                            let boost = habitStore.unigramBoost(for: entry.word) * 50.0 + (prevBigrams[entry.word] ?? 0)
                            appendCandidate(Candidate(
                                text: entry.word,
                                consumedLength: consumed,
                                source: .pinyinPhrase,
                                score: 150_000.0 + Double(prefixCount * 10_000) + min(Double(entry.frequency), 100_000.0) * 0.4 + boost
                            ))
                        }
                    }
                }
            }
        }

        // 2. Pinyin Typo Correction (纠错系统: nihoa->你好, shneme->什么, jintan->今天, kdyi->可以)
        if !scheme.isShuangpin && (!foundExactPhrase || seg.hasTrailingPartial) {
            let corrections = TypoCorrector.suggestPinyinCorrections(
                for: composingText,
                segmenter: segmenter,
                lexicon: lexicon
            )
            for corr in corrections {
                if let entries = lexicon.words(forPinyin: corr.pinyinKey) {
                    for entry in entries.prefix(3) {
                        let score = 290_000.0 - corr.penalty * 20.0 + min(Double(entry.frequency), 180_000.0) * 0.8
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: score
                        ))
                    }
                } else if let chars = lexicon.singleChars[corr.pinyinKey] {
                    for (idx, ch) in chars.prefix(4).enumerated() {
                        appendCandidate(Candidate(
                            text: ch,
                            consumedLength: totalRawLen,
                            source: .pinyinSingle,
                            score: 125_000.0 - corr.penalty * 10.0 - Double(idx * 2000)
                        ))
                    }
                }
            }
        }

        // 3. Single-character candidates for the first syllable
        let firstSyllable = syllables[0]
        let firstConsumed = cumLens.first ?? totalRawLen
        let firstSyllableCandidates = candidateSyllables(for: firstSyllable, fuzzy: fuzzy)

        for (sylIdx, syl) in firstSyllableCandidates.enumerated() {
            if let chars = lexicon.singleChars[syl] {
                let exactPenalty = (syl == firstSyllable) ? 0.0 : Double((sylIdx + 1) * 18_000)
                for (charIdx, ch) in chars.prefix(36).enumerated() {
                    let baseScore = 130_000.0 - exactPenalty - Double(charIdx * 1800)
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

        // 4. Chinese-English mixed words
        if cleanRaw.count >= 2 {
            for (idx, item) in lexicon.englishCompletions(prefix: cleanRaw, limit: 2).enumerated() {
                let isExact = item.word == cleanRaw
                let base = isExact ? 175_000.0 : 85_000.0 - Double(idx * 6000)
                appendCandidate(Candidate(
                    text: applyCasing(of: cleanRaw, to: item.word),
                    consumedLength: totalRawLen,
                    source: .englishWord,
                    score: base
                ))
            }
        }

        // 5. Raw Latin fallback
        appendCandidate(Candidate(
            text: cleanRaw,
            consumedLength: totalRawLen,
            source: .rawInput,
            score: 100.0
        ))

        results.sort { $0.score > $1.score }
        if results.count > 40 {
            results = Array(results.prefix(40))
        }

        currentCandidates = results
        isShowingPredictions = false
        return EngineSnapshot(
            composingDisplay: seg.displayText,
            candidates: results,
            isShowingPredictions: false
        )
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

    private func assembleSentence(syllables: [String]) -> String? {
        guard syllables.count >= 2 else { return nil }
        var output = ""
        var i = 0
        while i < syllables.count {
            var matched = false
            let maxSpan = min(5, syllables.count - i)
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
                let syl = syllables[i]
                if let ch = lexicon.singleChars[syl]?.first {
                    output.append(ch)
                } else if let pref = lexicon.syllablesWithPrefix(syl, limit: 1).first,
                          let ch = lexicon.singleChars[pref]?.first {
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
        guard let ctx = context?.trimmingCharacters(in: .whitespacesAndNewlines), !ctx.isEmpty else {
            return nil
        }
        if isEnglish {
            return ctx.split(whereSeparator: { $0.isWhitespace }).last.map { String($0) }
        } else {
            return String(ctx.suffix(2))
        }
    }
}
