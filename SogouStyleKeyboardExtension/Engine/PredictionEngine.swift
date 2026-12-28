import Foundation

/// Computes immediate post-commit next-word & punctuation predictions.
/// Keeps the candidate bar cleanly EMPTY when nothing has been typed in the input field yet!
public final class PredictionEngine {
    private let lexicon: LexiconStore
    private let habitStore: UserHabitStore

    private let chinesePunctuationSet: Set<String> = ["，", "。", "？", "！", "、", "~", "……", "：", "；"]
    private let englishPunctuationSet: Set<String> = [",", ".", "?", "!", ":", ";"]

    public init(lexicon: LexiconStore = .shared, habitStore: UserHabitStore = .shared) {
        self.lexicon = lexicon
        self.habitStore = habitStore
    }

    public func predictNext(
        after committedToken: String?,
        documentContextBefore: String?,
        mode: InputLanguageMode,
        limit: Int = 14
    ) -> [Candidate] {
        guard KeyboardSettings.shared.smartPredictionEnabled else { return [] }

        // Keep candidate bar cleanly blank when input box is empty (no unsolicited starter words!)
        let docTrimmed = (documentContextBefore ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !docTrimmed.isEmpty else {
            return []
        }

        let contextText = String(docTrimmed.suffix(24))
        if mode == .english && isAsciiWordContext(contextText) {
            return predictEnglish(context: contextText, limit: limit)
        } else {
            return predictChinese(committedToken: committedToken, context: contextText, limit: limit)
        }
    }

    private func predictChinese(committedToken: String?, context: String, limit: Int) -> [Candidate] {
        var scoreMap: [String: Double] = [:]

        var lookupKeys: [(key: String, multiplier: Double)] = []
        if let token = committedToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty, context.hasSuffix(token) {
            lookupKeys.append((token, 1.40))
        }
        let chars = Array(context)
        for length in [4, 3, 2, 1] where chars.count >= length {
            let suffix = String(chars.suffix(length))
            if !lookupKeys.contains(where: { $0.key == suffix }) {
                let mult: Double = length >= 2 ? 1.15 : 0.72
                lookupKeys.append((suffix, mult))
            }
        }

        for (key, mult) in lookupKeys {
            // 0. User-configured custom bigram rules
            let customNexts = CustomConfigStore.shared.matchingCustomBigrams(forTrigger: key, isEnglish: false)
            for (idx, nextText) in customNexts.enumerated() {
                scoreMap[nextText] = max(scoreMap[nextText] ?? 0, (48000.0 - Double(idx * 500)) * mult)
            }

            // 1. Personal real-time learned bigrams (后天学习)
            let userNexts = habitStore.predictedNextTokens(after: key, isEnglish: false)
            for item in userNexts {
                let boost = (14000.0 + item.score * 2.4) * mult
                scoreMap[item.next] = max(scoreMap[item.next] ?? 0, boost)
            }

            // 2. Built-in 6,300+ trigger bigram & punctuation dictionary
            let staticNexts = lexicon.zhBigramNexts(for: key)
            for entry in staticNexts {
                let base = Double(entry.weight) * mult
                scoreMap[entry.next] = (scoreMap[entry.next] ?? 0) + base
            }
        }

        if let lastChar = chars.last.map({ String($0) }), chinesePunctuationSet.contains(lastChar) {
            return []
        } else {
            let fallbackPuncs: [(String, Double)] = [("，", 1800), ("。", 1500), ("？", 1100), ("！", 1000)]
            for (p, s) in fallbackPuncs {
                scoreMap[p] = max(scoreMap[p] ?? 0, s)
            }
        }

        let sorted = scoreMap.sorted { $0.value > $1.value }
        return sorted.prefix(limit).map { (text, score) in
            let isPunc = chinesePunctuationSet.contains(text)
            return Candidate(
                text: text,
                consumedLength: 0,
                source: isPunc ? .punctuation : .prediction,
                score: score
            )
        }
    }

    private func predictEnglish(context: String, limit: Int) -> [Candidate] {
        let tokens = context.split(whereSeparator: { $0.isWhitespace })
        guard let lastRaw = tokens.last else { return [] }
        let lastWord = String(lastRaw).lowercased()

        if let lastCh = lastWord.last.map({ String($0) }), englishPunctuationSet.contains(lastCh) {
            return []
        }

        var scoreMap: [String: Double] = [:]

        for (idx, nextText) in CustomConfigStore.shared.matchingCustomBigrams(forTrigger: lastWord, isEnglish: true).enumerated() {
            scoreMap[nextText] = max(scoreMap[nextText] ?? 0, 48000.0 - Double(idx * 500))
        }
        for item in habitStore.predictedNextTokens(after: lastWord, isEnglish: true) {
            scoreMap[item.next] = max(scoreMap[item.next] ?? 0, 14000.0 + item.score * 2.4)
        }
        for entry in lexicon.enBigramNexts(for: lastWord) {
            scoreMap[entry.next] = (scoreMap[entry.next] ?? 0) + Double(entry.weight)
        }

        let fallbacks: [(String, Double)] = [
            ("the", 2400), ("to", 2300), ("and", 2200), ("is", 2100),
            ("you", 2000), (",", 1900), (".", 1850), ("?", 1500), ("!", 1400)
        ]
        for (word, score) in fallbacks where word != lastWord {
            scoreMap[word] = max(scoreMap[word] ?? 0, score)
        }

        let sorted = scoreMap.sorted { $0.value > $1.value }
        return sorted.prefix(limit).map { (text, score) in
            let isPunc = englishPunctuationSet.contains(text)
            return Candidate(
                text: text,
                consumedLength: 0,
                source: isPunc ? .punctuation : .prediction,
                score: score,
                appendsTrailingSpace: !isPunc && KeyboardSettings.shared.englishAutoSpaceEnabled
            )
        }
    }

    private func isAsciiWordContext(_ text: String) -> Bool {
        guard let lastScalar = text.unicodeScalars.last else { return false }
        return lastScalar.isASCII
    }
}
