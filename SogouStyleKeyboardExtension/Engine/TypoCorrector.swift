import Foundation

/// Ultra-fast (<1ms) QWERTY Pinyin & English typo correction engine.
/// Handles:
/// 1. Accidental double letters (e.g. "jintiian" -> "jintian", "helllo" -> "hello")
/// 2. Adjacent-character transpositions (e.g. "nihoa" -> "nihao", "shneme" -> "shenme", "thansk" -> "thanks")
/// 3. Common missing-letter Pinyin slips (e.g. "sheme" -> "shenme", "wome" -> "women", "jintan" -> "jintian")
/// 4. Physical QWERTY neighbor substitutions (e.g. "kdyi" -> "keyi", "haodw" -> "haode", "hellp" -> "hello")
public struct TypoCorrector {

    private static let qwertyNeighbors: [Character: [Character]] = [
        "q": ["w", "a", "s"],
        "w": ["q", "e", "a", "s", "d"],
        "e": ["w", "r", "s", "d", "f"],
        "r": ["e", "t", "d", "f", "g"],
        "t": ["r", "y", "f", "g", "h"],
        "y": ["t", "u", "g", "h", "j"],
        "u": ["y", "i", "h", "j", "k"],
        "i": ["u", "o", "j", "k", "l"],
        "o": ["i", "p", "k", "l"],
        "p": ["o", "l"],
        "a": ["q", "w", "s", "z"],
        "s": ["q", "w", "e", "a", "d", "z", "x"],
        "d": ["w", "e", "r", "s", "f", "x", "c"],
        "f": ["e", "r", "t", "d", "g", "c", "v"],
        "g": ["r", "t", "y", "f", "h", "v", "b"],
        "h": ["t", "y", "u", "g", "j", "b", "n"],
        "j": ["y", "u", "i", "h", "k", "n", "m"],
        "k": ["u", "i", "o", "j", "l", "m"],
        "l": ["i", "o", "p", "k"],
        "z": ["a", "s", "x"],
        "x": ["z", "s", "d", "c"],
        "c": ["x", "d", "f", "v"],
        "v": ["c", "f", "g", "b"],
        "b": ["v", "g", "h", "n"],
        "n": ["b", "h", "j", "m"],
        "m": ["n", "j", "k"]
    ]

    private static let commonPinyinFixes: [String: String] = [
        "sheme": "shenme", "shneme": "shenme", "shemne": "shenme",
        "zeme": "zenme", "zneme": "zenme", "zemne": "zenme",
        "wome": "women", "woemn": "women", "wmoen": "women",
        "nime": "nimen", "niemn": "nimen",
        "tame": "tamen", "taemn": "tamen",
        "nihoa": "nihao", "niaho": "nihao", "inhao": "nihao",
        "jintan": "jintian", "jinitan": "jintian", "jitnian": "jintian",
        "mingtan": "mingtian", "migntian": "mingtian",
        "xinzai": "xianzai", "xiazai": "xianzai",
        "xieixe": "xiexie", "xeixie": "xiexie",
        "kyei": "keyi", "kexi": "keyi",
        "zhdao": "zhidao", "zihdao": "zhidao",
        "haodw": "haode", "hadoe": "haode",
        "meiyuo": "meiyou", "mieyou": "meiyou",
        "xihuna": "xihuan", "xihaun": "xihuan",
        "shijain": "shijian", "shijna": "shijian",
        "tinaqi": "tianqi", "tainqi": "tianqi"
    ]

    /// Generates high-confidence corrected pinyin candidates when raw input has typos.
    public static func suggestPinyinCorrections(
        for raw: String,
        segmenter: PinyinSegmenter,
        lexicon: LexiconStore
    ) -> [(pinyinKey: String, penalty: Double)] {
        let lower = raw.lowercased().replacingOccurrences(of: "'", with: "")
        guard lower.count >= 2 && lower.count <= 14 else { return [] }

        var candidates: [(pinyinKey: String, penalty: Double)] = []
        var seen = Set<String>()

        func tryCandidate(_ str: String, penalty: Double) {
            guard str != lower else { return }
            let seg = segmenter.segment(str, scheme: .fullPinyin)
            guard !seg.hasTrailingPartial && !seg.syllables.isEmpty else { return }
            let key = seg.syllables.joined(separator: " ")
            guard seen.insert(key).inserted else { return }
            // Only accept corrections that match a real lexicon phrase or clean 1-syllable valid pinyin
            if lexicon.words(forPinyin: key) != nil || (seg.syllables.count == 1 && lexicon.validSyllables.contains(key)) {
                candidates.append((key, penalty))
            }
        }

        // 1. Direct common slip map
        if let fixed = commonPinyinFixes[lower] {
            tryCandidate(fixed, penalty: 800)
        }

        // 2. Collapse accidental consecutive duplicate letters (e.g. "jintiian" -> "jintian")
        let chars = Array(lower)
        var deduped = ""
        for ch in chars {
            if deduped.last != ch { deduped.append(ch) }
        }
        if deduped.count < chars.count {
            tryCandidate(deduped, penalty: 1200)
        }

        // 3. Adjacent character swaps (transpositions: #1 real thumb typing mistake)
        for i in 0..<(chars.count - 1) {
            if chars[i] == chars[i + 1] { continue }
            var swapped = chars
            swapped.swapAt(i, i + 1)
            tryCandidate(String(swapped), penalty: 1400)
            if candidates.count >= 4 { return candidates }
        }

        // 4. Single-character QWERTY neighbor substitution (bounded for <0.5ms speed)
        if candidates.isEmpty && chars.count <= 10 {
            for i in 0..<chars.count {
                guard let neighbors = qwertyNeighbors[chars[i]] else { continue }
                for nb in neighbors {
                    var mutated = chars
                    mutated[i] = nb
                    tryCandidate(String(mutated), penalty: 2200)
                    if candidates.count >= 4 { return candidates }
                }
            }
        }

        return candidates
    }

    /// Generates fast English typo corrections (transposition, double-letter collapse, QWERTY neighbor sub).
    public static func suggestEnglishCorrections(
        for raw: String,
        lexicon: LexiconStore,
        limit: Int = 5
    ) -> [(word: String, score: Double)] {
        let lower = raw.lowercased()
        guard lower.count >= 2 && lower.count <= 14 else { return [] }

        var results: [(word: String, score: Double)] = []
        var seen = Set<String>()

        func checkWord(_ w: String, penalty: Double) {
            guard w != lower, seen.insert(w).inserted else { return }
            if let baseScore = lexicon.englishWordFrequency(w) {
                results.append((w, Double(baseScore) - penalty))
            }
        }

        let chars = Array(lower)

        // 1. Double-letter collapse ("helllo" -> "hello")
        for i in 0..<(chars.count - 1) where chars[i] == chars[i + 1] {
            var copy = chars
            copy.remove(at: i)
            checkWord(String(copy), penalty: 1200)
        }

        // 2. Adjacent transpositions ("hte" -> "the", "thansk" -> "thanks", "becuase" -> "because")
        for i in 0..<(chars.count - 1) where chars[i] != chars[i + 1] {
            var swapped = chars
            swapped.swapAt(i, i + 1)
            checkWord(String(swapped), penalty: 1400)
        }

        // 3. Single missing letter deletion ("helllo" / extra key slip "helplo" -> "hello")
        if chars.count >= 4 {
            for i in 0..<chars.count {
                var copy = chars
                copy.remove(at: i)
                checkWord(String(copy), penalty: 2000)
            }
        }

        // 4. QWERTY adjacent-key substitution ("hellp" -> "hello", "gppd" -> "good")
        if results.count < limit && chars.count <= 10 {
            for i in 0..<chars.count {
                guard let neighbors = qwertyNeighbors[chars[i]] else { continue }
                for nb in neighbors {
                    var copy = chars
                    copy[i] = nb
                    checkWord(String(copy), penalty: 2400)
                }
            }
        }

        results.sort { $0.score > $1.score }
        return Array(results.prefix(limit))
    }
}
