import Foundation

/// Computes immediate post-commit next-word & punctuation predictions using:
/// 1. User-configured custom bigram rules (highest priority)
/// 2. Real-time learned personal bigrams & recency weights (`UserHabitStore`)
/// 3. Rich 6,300+ trigger offline bigram & punctuation lexicon (`LexiconStore`)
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

        var lookupKeys: [(key: String, multiplier: Double)] = []
        if let token = committedToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            lookupKeys.append((token, 1.40))
        }
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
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

            // 1. Personal real-time learned bigrams (后天学习 — outranks static lexicon!)
            let userNexts = habitStore.predictedNextTokens(after: key, isEnglish: false)
            for item in userNexts {
                let boost = (12000.0 + item.score * 2.2) * mult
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
            let starters = ["我", "你", "好的", "今天", "其实", "但是", "那", "可以", "真的", "哈哈"]
            for (idx, word) in starters.enumerated() {
                scoreMap[word] = max(scoreMap[word] ?? 0, Double(7000 - idx * 300))
            }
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
        let tokens = context
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
        guard let lastRaw = tokens.last else {
            return defaultStarterPredictions(mode: .english)
        }
        let lastWord = String(lastRaw).lowercased()

        var scoreMap: [String: Double] = [:]

        // 0. Custom English bigram rules
        for (idx, nextText) in CustomConfigStore.shared.matchingCustomBigrams(forTrigger: lastWord, isEnglish: true).enumerated() {
            scoreMap[nextText] = max(scoreMap[nextText] ?? 0, 48000.0 - Double(idx * 500))
        }

        // 1. Learned personal English bigrams
        for item in habitStore.predictedNextTokens(after: lastWord, isEnglish: true) {
            scoreMap[item.next] = max(scoreMap[item.next] ?? 0, 12000.0 + item.score * 2.2)
        }

        // 2. Built-in English bigrams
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
