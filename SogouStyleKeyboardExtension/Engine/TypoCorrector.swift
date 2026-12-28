import Foundation

/// High-precision, <1ms QWERTY Pinyin & English typo correction engine.
/// - NEVER overrides already-valid exact 1-syllable pinyin (fixes `xiao -> 喜爱` bug!)
/// - Full QWERTY adjacent-key neighbor substitution (`kdyi -> keyi`, `jinyian -> jintian`, `xuao -> xiao`)
/// - Adjacent character transposition (`nihoa -> nihao`, `shneme -> shenme`, `thansk -> thanks`)
/// - Missing nasal/medial letter insertion (`woxiag -> woxiang`, `woxang -> woxiang`, `sheme -> shenme`, `jintan -> jintian`)
/// - Accidental double-letter collapse (`jintiian -> jintian`, `helllo -> hello`)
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

    /// Generates high-confidence corrected pinyin keys ONLY for invalid/unmatched inputs.
    public static func suggestPinyinCorrections(
        for raw: String,
        segmenter: PinyinSegmenter,
        lexicon: LexiconStore
    ) -> [(pinyinKey: String, penalty: Double)] {
        let lower = raw.lowercased().replacingOccurrences(of: "'", with: "")
        guard lower.count >= 2 && lower.count <= 14 else { return [] }

        // Guard: if raw itself is already a valid 1-syllable pinyin (like "xiao", "ge", "an"),
        // NEVER mutate it into another syllable!
        if lexicon.validSyllables.contains(lower) {
            return []
        }

        var scored: [(pinyinKey: String, score: Double, penalty: Double)] = []
        var seen = Set<String>()

        func tryCandidate(_ str: String, penalty: Double) {
            guard str != lower else { return }
            let segs = segmenter.allTopSegmentations(str, scheme: .fullPinyin, maxPaths: 2)
            for seg in segs where seg.isAllCompleteValid {
                let key = seg.syllables.joined(separator: " ")
                guard seen.insert(key).inserted else { continue }
                if let entries = lexicon.words(forPinyin: key), let top = entries.first {
                    scored.append((key, Double(top.frequency) - penalty * 30.0, penalty))
                } else if seg.syllables.count == 1 && lexicon.validSyllables.contains(key) {
                    scored.append((key, 10000.0 - penalty * 10.0, penalty))
                }
            }
        }

        let chars = Array(lower)

        // 1. Collapse accidental double letters ("jintiian" -> "jintian", "woxxiang" -> "woxiang")
        var deduped = ""
        for ch in chars {
            if deduped.last != ch { deduped.append(ch) }
        }
        if deduped.count < chars.count {
            tryCandidate(deduped, penalty: 800)
        }

        // 2. Adjacent transpositions ("nihoa" -> "nihao", "shneme" -> "shenme", "woemn" -> "women")
        for i in 0..<(chars.count - 1) where chars[i] != chars[i + 1] {
            var swapped = chars
            swapped.swapAt(i, i + 1)
            tryCandidate(String(swapped), penalty: 1000)
        }

        // 3. Missing nasal / medial letter insertion ("woxiag" -> "woxiang", "sheme" -> "shenme", "jintan" -> "jintian")
        let commonMissing: [Character] = ["n", "i", "u", "g", "h", "a", "e", "o"]
        if chars.count >= 3 && chars.count <= 11 {
            // Prioritize inserting before trailing/medial 'g', 'a', 'e', 'o', or at end
            for i in 1...chars.count {
                let before = chars[i - 1]
                let after: Character? = (i < chars.count) ? chars[i] : nil
                for ins in commonMissing {
                    // Quick filter to keep search tiny and <0.4ms
                    if ins == "n" && (after == "g" || before == "a" || before == "e" || before == "i" || before == "u") {
                        var copy = chars; copy.insert(ins, at: i)
                        tryCandidate(String(copy), penalty: 1100)
                    } else if ins == "g" && before == "n" {
                        var copy = chars; copy.insert(ins, at: i)
                        tryCandidate(String(copy), penalty: 1200)
                    } else if (ins == "i" || ins == "u") && (after == "a" || after == "o" || after == "e") {
                        var copy = chars; copy.insert(ins, at: i)
                        tryCandidate(String(copy), penalty: 1200)
                    } else if ins == "h" && (before == "z" || before == "c" || before == "s") {
                        var copy = chars; copy.insert(ins, at: i)
                        tryCandidate(String(copy), penalty: 1300)
                    } else if i == chars.count && (ins == "a" || ins == "e" || ins == "o" || ins == "n" || ins == "g") {
                        var copy = chars; copy.insert(ins, at: i)
                        tryCandidate(String(copy), penalty: 1400)
                    }
                }
            }
        }

        // 4. Full QWERTY neighbor-key substitutions across every position ("kdyi" -> "keyi", "jintuan" -> "jintian", "xuao" -> "xiao")
        if chars.count <= 11 {
            for i in 0..<chars.count {
                guard let neighbors = qwertyNeighbors[chars[i]] else { continue }
                for nb in neighbors {
                    var mutated = chars
                    mutated[i] = nb
                    tryCandidate(String(mutated), penalty: 1500)
                }
            }
        }

        // 5. Extra stray letter deletion ("jintians" / "woxiangd" -> "woxiang")
        if chars.count >= 4 && chars.count <= 12 {
            for i in 0..<chars.count {
                var copy = chars
                copy.remove(at: i)
                tryCandidate(String(copy), penalty: 1800)
            }
        }

        scored.sort { $0.score > $1.score }
        return scored.prefix(5).map { ($0.pinyinKey, $0.penalty) }
    }

    /// Generates fast English typo corrections (double-letter, transposition, extra char, QWERTY neighbor sub).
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
            if let hot = lexicon.hotEnglishExact(for: w) {
                results.append((hot, 22000.0 - penalty))
            } else if let baseScore = lexicon.englishWordFrequency(w) {
                results.append((w, Double(baseScore) - penalty))
            }
        }

        let chars = Array(lower)

        for i in 0..<(chars.count - 1) where chars[i] == chars[i + 1] {
            var copy = chars; copy.remove(at: i)
            checkWord(String(copy), penalty: 1000)
        }
        for i in 0..<(chars.count - 1) where chars[i] != chars[i + 1] {
            var swapped = chars; swapped.swapAt(i, i + 1)
            checkWord(String(swapped), penalty: 1200)
        }
        if chars.count >= 4 {
            for i in 0..<chars.count {
                var copy = chars; copy.remove(at: i)
                checkWord(String(copy), penalty: 1800)
            }
        }
        if chars.count <= 11 {
            for i in 0..<chars.count {
                guard let neighbors = qwertyNeighbors[chars[i]] else { continue }
                for nb in neighbors {
                    var copy = chars; copy[i] = nb
                    checkWord(String(copy), penalty: 2000)
                }
            }
        }

        results.sort { $0.score > $1.score }
        return Array(results.prefix(limit))
    }
}
