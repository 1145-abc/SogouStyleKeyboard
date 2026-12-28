import Foundation

/// Computes immediate post-commit next-word & punctuation predictions using
/// static bigram tables + local UserHabitStore frequency/recency weights.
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

        let contextText = extractContext(committedToken: committedToken, documentBefore: documentContextBefore)
        guard !contextText.isEmpty else {
            return defaultStarterPredictions(mode: mode)
        }

        if mode == .english && isAsciiWordContext(contextText) {
            return predictEnglish(context: contextText, limit: limit)
        } else {
            return predictChinese(committedToken: committedToken, context: contextText, limit: limit)
        }
    }

    private func predictChinese(committedToken: String?, context: String, limit: Int) -> [Candidate] {
        var scoreMap: [String: Double] = [:]

        // Build lookup keys from longest to shortest (exact committed token, last 3/2/1 chars)
        var lookupKeys: [(key: String, multiplier: Double)] = []
        if let token = committedToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            lookupKeys.append((token, 1.35))
        }
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        for length in [4, 3, 2, 1] where chars.count >= length {
            let suffix = String(chars.suffix(length))
            if !lookupKeys.contains(where: { $0.key == suffix }) {
                let mult: Double = length >= 2 ? 1.1 : 0.72
                lookupKeys.append((suffix, mult))
            }
        }

        for (key, mult) in lookupKeys {
            // 0. User-configured custom bigram rules (Hamster-style preset associations)
            let customNexts = CustomConfigStore.shared.matchingCustomBigrams(forTrigger: key, isEnglish: false)
            for (idx, nextText) in customNexts.enumerated() {
                scoreMap[nextText] = max(scoreMap[nextText] ?? 0, (42000.0 - Double(idx * 500)) * mult)
            }

            // 1. Personal local bigram habits (highest priority for user adaptation)
            let userNexts = habitStore.predictedNextTokens(after: key, isEnglish: false)
            for item in userNexts {
                let boost = item.score * mult * 1.45
                scoreMap[item.next] = max(scoreMap[item.next] ?? 0, boost)
            }

            // 2. Built-in static bigram & punctuation dictionary
            if let staticNexts = lexicon.zhBigrams[key] {
                for entry in staticNexts {
                    let base = Double(entry.weight) * mult
                    scoreMap[entry.next] = (scoreMap[entry.next] ?? 0) + base
                }
            }
        }

        // If user just ended with punctuation, offer fresh sentence starters
        if let lastChar = chars.last.map({ String($0) }), chinesePunctuationSet.contains(lastChar) {
            let starters = ["我", "你", "好的", "今天", "其实", "但是", "那", "可以", "真的", "哈哈"]
            for (idx, word) in starters.enumerated() {
                scoreMap[word] = max(scoreMap[word] ?? 0, Double(7000 - idx * 300))
            }
        } else {
            // Ensure helpful trailing punctuation is always reachable in predictions
            let fallbackPuncs: [(String, Double)] = [("，", 1800), ("。", 1500), ("？", 1100), ("！", 1000)]
            for (p, s) in fallbackPuncs {
                scoreMap[p] = max(scoreMap[p] ?? 0, s)
            }
        }

        let sorted = scoreMap.sorted { $0.value > $1.value }
        var candidates: [Candidate] = []
        for (text, score) in sorted.prefix(limit) {
            let isPunc = chinesePunctuationSet.contains(text)
            candidates.append(Candidate(
                text: text,
                consumedLength: 0,
                source: isPunc ? .punctuation : .prediction,
                score: score
            ))
        }
        return candidates
    }

    private func predictEnglish(context: String, limit: Int) -> [Candidate] {
        let tokens = context
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
        guard let lastRaw = tokens.last else {
            return defaultStarterPredictions(mode: .english)
        }
        let lastWord = String(lastRaw).lowercased()

        var scoreMap: [String: Double] = [:]

        // 0. User-configured custom English bigram rules
        for (idx, nextText) in CustomConfigStore.shared.matchingCustomBigrams(forTrigger: lastWord, isEnglish: true).enumerated() {
            scoreMap[nextText] = max(scoreMap[nextText] ?? 0, 42000.0 - Double(idx * 500))
        }

        // 1. Personal local English bigrams
        for item in habitStore.predictedNextTokens(after: lastWord, isEnglish: true) {
            scoreMap[item.next] = max(scoreMap[item.next] ?? 0, item.score * 1.5)
        }

        // 2. Built-in English bigrams
        if let staticNexts = lexicon.enBigrams[lastWord] {
            for entry in staticNexts {
                scoreMap[entry.next] = (scoreMap[entry.next] ?? 0) + Double(entry.weight)
            }
        }

        // 3. Fallback common continuations + punctuation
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

    private func defaultStarterPredictions(mode: InputLanguageMode) -> [Candidate] {
        let list: [String] = (mode == .chinese)
            ? ["你好", "今天", "好的", "谢谢", "可以", "请问", "哈哈", "我在"]
            : ["Hello", "Thanks", "I", "The", "How", "Please", "Good", "Yes"]
        return list.enumerated().map { idx, text in
            Candidate(
                text: text,
                consumedLength: 0,
                source: .prediction,
                score: Double(5000 - idx * 200),
                appendsTrailingSpace: mode == .english && KeyboardSettings.shared.englishAutoSpaceEnabled
            )
        }
    }

    private func extractContext(committedToken: String?, documentBefore: String?) -> String {
        if let doc = documentBefore, !doc.isEmpty {
            return String(doc.suffix(24))
        }
        return committedToken ?? ""
    }

    private func isAsciiWordContext(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lastScalar = trimmed.unicodeScalars.last else { return false }
        return lastScalar.isASCII
    }
}
