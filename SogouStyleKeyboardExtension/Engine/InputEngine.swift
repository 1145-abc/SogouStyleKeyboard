import Foundation
import UIKit

public struct EngineSnapshot {
    public let composingDisplay: String
    public let candidates: [Candidate]
    public let isShowingPredictions: Bool
}

/// Unified Chinese (Full Pinyin / Shuangpin) + English real-time candidate & continuous prediction engine.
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
            return refreshPredictions(documentContextBefore: documentContextBefore)
        }
        composingText.removeLast()
        if composingText.isEmpty {
            return refreshPredictions(documentContextBefore: documentContextBefore)
        }
        return recomputeCandidates()
    }

    @discardableResult
    public func clearComposing(documentContextBefore: String?) -> EngineSnapshot {
        composingText = ""
        return refreshPredictions(documentContextBefore: documentContextBefore)
    }

    /// Commits a candidate, records user habit frequencies/bigrams, and immediately
    /// computes either remaining composing candidates or next-word continuous predictions.
    public func commitCandidate(
        _ candidate: Candidate,
        documentContextBefore: String?
    ) -> (textToInsert: String, snapshot: EngineSnapshot) {
        let previous = lastCommittedToken ?? extractPreviousToken(from: documentContextBefore, isEnglish: languageMode == .english)

        // Capture pinyin key if committing a full multi-char Chinese word
        let consumedPinyinKey: String?
        if languageMode == .chinese && candidate.consumedLength > 0 && candidate.text.count >= 2 {
            let prefixRaw = String(composingText.prefix(candidate.consumedLength))
            let seg = segmenter.segment(prefixRaw, scheme: KeyboardSettings.shared.pinyinScheme)
            consumedPinyinKey = seg.syllables.joined(separator: " ")
        } else {
            consumedPinyinKey = nil
        }

        // Update composing buffer
        if candidate.consumedLength > 0 && candidate.consumedLength <= composingText.count {
            composingText.removeFirst(candidate.consumedLength)
            while composingText.hasPrefix("'") {
                composingText.removeFirst()
            }
        } else if candidate.source != .prediction && candidate.source != .punctuation {
            composingText = ""
        }

        // Record personal habit & bigram transition
        let isEnglishToken = (languageMode == .english) || candidate.source == .englishWord
        habitStore.recordCommit(
            token: candidate.text,
            previousToken: previous,
            pinyinKey: consumedPinyinKey,
            isEnglish: isEnglishToken
        )
        lastCommittedToken = candidate.text

        // Prepare output text (English mode smart trailing space when configured)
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
        if !raw.isEmpty {
            let prev = lastCommittedToken ?? extractPreviousToken(from: documentContextBefore, isEnglish: true)
            habitStore.recordCommit(token: raw, previousToken: prev, isEnglish: true)
            lastCommittedToken = raw
        }
        let updatedDoc = (documentContextBefore ?? "") + raw
        let snap = refreshPredictions(documentContextBefore: updatedDoc)
        return (raw, snap)
    }

    /// Call whenever external punctuation/symbol is inserted directly so continuous prediction stays alive.
    @discardableResult
    public func notifyDirectInsertion(_ text: String, documentContextBefore: String?) -> EngineSnapshot {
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
            scored[item.word] = max(scored[item.word] ?? 0, 12000.0 + item.score)
        }

        // 2. Built-in high-frequency English Trie
        for item in lexicon.englishCompletions(prefix: lower, limit: 16) {
            let userBoost = habitStore.unigramBoost(for: item.word)
            let exactBonus = (item.word == lower) ? 3500.0 : 0.0
            let score = Double(item.frequency) + userBoost + exactBonus
            scored[item.word] = max(scored[item.word] ?? 0, score)
        }

        // 3. System UITextChecker completion supplement (covers full English vocabulary with zero bundle bloat)
        if lower.count >= 2 {
            let range = NSRange(location: 0, length: (lower as NSString).length)
            if let completions = textChecker.completions(forPartialWordRange: range, in: lower, language: "en_US") {
                for (idx, word) in completions.prefix(10).enumerated() {
                    let w = word.lowercased()
                    if scored[w] == nil {
                        scored[w] = Double(6500 - idx * 250)
                    }
                }
            }
            // Fuzzy spelling guesses if very few prefix matches
            if scored.count < 4, let guesses = textChecker.guesses(forWordRange: range, in: lower, language: "en_US") {
                for (idx, guess) in guesses.prefix(5).enumerated() {
                    let g = guess.lowercased()
                    if scored[g] == nil {
                        scored[g] = Double(4800 - idx * 200)
                    }
                }
            }
        }

        // Context bigram boost from previous English word
        if let prev = lastCommittedToken?.lowercased() {
            for bg in habitStore.predictedNextTokens(after: prev, isEnglish: true) where bg.next.hasPrefix(lower) {
                scored[bg.next] = (scored[bg.next] ?? 6000) + bg.score
            }
            if let staticBgs = lexicon.enBigrams[prev] {
                for bg in staticBgs where bg.next.hasPrefix(lower) {
                    scored[bg.next] = (scored[bg.next] ?? 6000) + Double(bg.weight) * 0.45
                }
            }
        }

        let sortedWords = scored.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key.count < rhs.key.count
        }

        let autoSpace = KeyboardSettings.shared.englishAutoSpaceEnabled
        var list: [Candidate] = []
        var seenDisplay = Set<String>()

        // 0. User-configured custom preset phrases matching English code (e.g. "omw" -> "On my way!")
        for (idx, preset) in CustomConfigStore.shared.matchingCustomPhrases(forCode: lower).prefix(4).enumerated() {
            let isExact = preset.code.lowercased() == lower
            if seenDisplay.insert(preset.text).inserted {
                list.append(Candidate(
                    text: preset.text,
                    consumedLength: rawLen,
                    source: .customPhrase,
                    score: isExact ? 32000.0 - Double(idx * 100) : 14000.0 - Double(idx * 100),
                    appendsTrailingSpace: false
                ))
            }
        }

        // Always keep user's exact typed text easily accessible if it's not already #1
        for (word, score) in sortedWords.prefix(18) {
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

        // Helper for contextual boost
        let prevToken = lastCommittedToken
        let prevUserBigrams: [String: Double] = {
            guard let prev = prevToken else { return [:] }
            var map: [String: Double] = [:]
            for item in habitStore.predictedNextTokens(after: prev, isEnglish: false) {
                map[item.next] = item.score
            }
            if let staticList = lexicon.zhBigrams[prev] {
                for item in staticList {
                    map[item.next] = (map[item.next] ?? 0) + Double(item.weight) * 0.4
                }
            }
            return map
        }()

        // 0. User-configured custom preset phrases (e.g. "yx" -> "example@icloud.com", "ok" -> "好的，没问题！")
        let cleanRaw = composingText.replacingOccurrences(of: "'", with: "").lowercased()
        for (idx, preset) in CustomConfigStore.shared.matchingCustomPhrases(forCode: cleanRaw).prefix(5).enumerated() {
            let isExact = preset.code.lowercased() == cleanRaw
            appendCandidate(Candidate(
                text: preset.text,
                consumedLength: totalRawLen,
                source: .customPhrase,
                score: isExact ? 32000.0 - Double(idx * 100) : 15500.0 - Double(idx * 100)
            ))
        }

        // 1. Full sequence exact & fuzzy phrase match (plus user custom phrases)
        if syllables.count >= 2 {
            let fullKey = syllables.joined(separator: " ")

            // 1a. User custom learned phrases
            for custom in habitStore.customWords(forPinyinKey: fullKey) {
                let score = 26000.0 + habitStore.unigramBoost(for: custom) + (prevUserBigrams[custom] ?? 0)
                appendCandidate(Candidate(text: custom, consumedLength: totalRawLen, source: .pinyinPhrase, score: score))
            }

            // 1b. Exact full pinyin phrase matches
            let keysToCheck = expandedPhraseKeys(syllables: syllables, fuzzy: fuzzy)
            for key in keysToCheck {
                if let entries = lexicon.wordsByPinyin[key] {
                    for entry in entries {
                        let boost = habitStore.unigramBoost(for: entry.word) + (prevUserBigrams[entry.word] ?? 0)
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: 20000.0 + Double(entry.frequency) + boost
                        ))
                    }
                }
            }

            // 1c. Abbreviated initial match (简拼, e.g., "jt" -> 今天, "tq" -> 天气, "nh" -> 你好)
            let initials = syllables.compactMap { $0.first }.map { String($0) }.joined()
            if initials.count == syllables.count, let abbrEntries = lexicon.wordsByInitials[initials] {
                for entry in abbrEntries.prefix(12) {
                    if matchesPrefixSyllables(candidatePinyin: entry.pinyin, typedSyllables: syllables) {
                        let boost = habitStore.unigramBoost(for: entry.word) + (prevUserBigrams[entry.word] ?? 0)
                        appendCandidate(Candidate(
                            text: entry.word,
                            consumedLength: totalRawLen,
                            source: .pinyinPhrase,
                            score: 16500.0 + Double(entry.frequency) + boost
                        ))
                    }
                }
            }

            // 1d. Greedy DP sentence composition when typing a longer sentence (e.g., "jintiantianqizhenhao")
            if let assembled = assembleSentence(syllables: syllables) {
                appendCandidate(Candidate(
                    text: assembled,
                    consumedLength: totalRawLen,
                    source: .pinyinSentence,
                    score: 19200.0
                ))
            }

            // 1e. Prefix sub-phrases (consuming first k syllables so user can select word-by-word)
            if syllables.count >= 3 {
                for prefixCount in stride(from: min(syllables.count - 1, 4), through: 2, by: -1) {
                    let subKey = syllables.prefix(prefixCount).joined(separator: " ")
                    let consumed = cumLens[prefixCount - 1]
                    if let entries = lexicon.wordsByPinyin[subKey] {
                        for entry in entries.prefix(3) {
                            let boost = habitStore.unigramBoost(for: entry.word) + (prevUserBigrams[entry.word] ?? 0)
                            appendCandidate(Candidate(
                                text: entry.word,
                                consumedLength: consumed,
                                source: .pinyinPhrase,
                                score: 13000.0 + Double(prefixCount * 400) + Double(entry.frequency) * 0.5 + boost
                            ))
                        }
                    }
                }
            }
        }

        // 2. Single-character candidates for the first syllable
        let firstSyllable = syllables[0]
        let firstConsumed = cumLens.first ?? totalRawLen
        let firstSyllableCandidates = candidateSyllables(for: firstSyllable, fuzzy: fuzzy)

        for (sylIdx, syl) in firstSyllableCandidates.enumerated() {
            if let chars = lexicon.singleChars[syl] {
                let exactPenalty = (syl == firstSyllable) ? 0.0 : Double((sylIdx + 1) * 1400)
                for (charIdx, ch) in chars.prefix(32).enumerated() {
                    let baseScore = 11000.0 - exactPenalty - Double(charIdx * 110)
                    let boost = habitStore.unigramBoost(for: ch) + (prevUserBigrams[ch] ?? 0)
                    appendCandidate(Candidate(
                        text: ch,
                        consumedLength: firstConsumed,
                        source: .pinyinSingle,
                        score: baseScore + boost
                    ))
                }
            }
        }

        // 3. Chinese-English mixed word support (e.g. typing "ios", "ok", "hello" in Chinese mode)
        let cleanLatin = composingText.replacingOccurrences(of: "'", with: "")
        if cleanLatin.count >= 2 {
            let enMatches = lexicon.englishCompletions(prefix: cleanLatin, limit: 2)
            for (idx, item) in enMatches.enumerated() {
                let isExact = item.word == cleanLatin.lowercased()
                let base = isExact ? 13500.0 : 7500.0 - Double(idx * 500)
                appendCandidate(Candidate(
                    text: applyCasing(of: cleanLatin, to: item.word),
                    consumedLength: totalRawLen,
                    source: .englishWord,
                    score: base
                ))
            }
        }

        // 4. Raw Latin fallback
        appendCandidate(Candidate(
            text: cleanLatin,
            consumedLength: totalRawLen,
            source: .rawInput,
            score: 100.0
        ))

        results.sort { $0.score > $1.score }
        if results.count > 45 {
            results = Array(results.prefix(45))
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
            let maxSpan = min(4, syllables.count - i)
            if maxSpan >= 2 {
                for span in stride(from: maxSpan, through: 2, by: -1) {
                    let key = syllables[i..<(i + span)].joined(separator: " ")
                    if let firstWord = lexicon.wordsByPinyin[key]?.first?.word {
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
