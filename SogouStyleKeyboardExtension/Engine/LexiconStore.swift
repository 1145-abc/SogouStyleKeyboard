import Foundation

public struct LexiconWordEntry {
    public let word: String
    public let pinyin: String
    public let frequency: Int
}

public struct BigramEntry {
    public let next: String
    public let weight: Int
}

/// Memory-lean, high-speed lexicon store (~9 MB RAM total):
/// - 8,105 Chinese single chars (414 syllables)
/// - 36,000 Chinese phrases (rime-ice base)
/// - 6,300+ Chinese & English bigram triggers
/// - 10,000+ English words (binary-search) + curated hot tech/AI terms (`ChatGPT`, `Gemini`, `token`, ...)
/// - Semantic Emoji & Symbol suggestions (`笑` -> 😂😄, `百分比` -> %)
public final class LexiconStore {
    public static let shared = LexiconStore()

    public private(set) var singleChars: [String: [String]] = [:]
    public private(set) var validSyllables: Set<String> = []
    private var sortedSyllables: [String] = []

    private var wordsByPinyin: [String: (csv: String, freq: Int)] = [:]
    private var initialsIndex: [String: [LexiconWordEntry]] = [:]
    /// Read-only memory-mapped Tier-2 dictionary (`zh_ext.tsv`, 716k+ extended phrases from rime-ice base+ext+others).
    /// Backed by clean file pages (near-zero dirty RAM) and queried via O(log N) binary search in <0.03ms.
    private var extData: Data?

    private var zhBigramsCSV: [String: String] = [:]
    private var enBigramsCSV: [String: String] = [:]

    private var enSortedWords: [String] = []
    private var enFrequencyMap: [String: Int] = [:]

    // Curated hot English/tech terms (lowercase key -> properly-cased display like "ChatGPT", "Gemini", "token")
    private var hotEnglishMap: [String: String] = [:]
    private var hotEnglishKeysSorted: [String] = []

    // Semantic word -> emoji/symbol suggestions ("笑" -> ["😂", "😄"], "百分比" -> ["%"])
    private var emojiCSVMap: [String: String] = [:]

    private let loadLock = NSLock()
    private let phraseLock = NSLock()
    private var isCoreLoaded = false

    private init() {
        loadIfNeeded()
    }

    public func loadIfNeeded() {
        loadLock.lock()
        let shouldLoadCore = !isCoreLoaded
        if shouldLoadCore { isCoreLoaded = true }
        loadLock.unlock()

        guard shouldLoadCore else { return }

        let bundle = Bundle(for: LexiconStore.self)
        loadZhSingle(bundle: bundle)
        loadCompactMap(resourceName: "zh_bigrams", bundle: bundle, into: &zhBigramsCSV)
        loadCompactMap(resourceName: "en_bigrams", bundle: bundle, into: &enBigramsCSV)
        loadCompactMap(resourceName: "zh_emoji", bundle: bundle, into: &emojiCSVMap)
        loadHotEnglish(bundle: bundle)
        loadEnWords(bundle: bundle)
        loadExtMapped(bundle: bundle)
        sortedSyllables = validSyllables.sorted()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.loadZhWordsAsync(bundle: bundle)
        }
    }

    public func words(forPinyin pinyin: String, includeExtended: Bool = true) -> [LexiconWordEntry]? {
        phraseLock.lock()
        let entry = wordsByPinyin[pinyin]
        phraseLock.unlock()

        var results: [LexiconWordEntry] = []
        var seen: Set<String> = []
        if let entry = entry {
            let baseFreq = entry.freq
            let parts = entry.csv.split(separator: ",")
            results.reserveCapacity(parts.count)
            for (idx, sub) in parts.enumerated() {
                let w = String(sub)
                if seen.insert(w).inserted {
                    let decayedFreq = max(10, baseFreq - idx * max(50, baseFreq / 10))
                    results.append(LexiconWordEntry(word: w, pinyin: pinyin, frequency: decayedFreq))
                }
            }
        }

        if includeExtended, let extEntries = extWords(forPinyin: pinyin) {
            for extEntry in extEntries where seen.insert(extEntry.word).inserted {
                results.append(extEntry)
            }
        }

        return results.isEmpty ? nil : results
    }

    private func loadExtMapped(bundle: Bundle) {
        if let url = bundle.url(forResource: "zh_ext", withExtension: "tsv")
            ?? Bundle.main.url(forResource: "zh_ext", withExtension: "tsv") {
            extData = try? Data(contentsOf: url, options: .mappedIfSafe)
        }
    }

    private func extWords(forPinyin pinyin: String) -> [LexiconWordEntry]? {
        guard let data = extData, !data.isEmpty, !pinyin.isEmpty else { return nil }
        let keyBytes = Array(pinyin.utf8)
        let kCount = keyBytes.count

        return data.withUnsafeBytes { rawBuf -> [LexiconWordEntry]? in
            let buf = rawBuf.bindMemory(to: UInt8.self)
            let n = buf.count
            var lo = 0
            var hi = n

            while lo < hi {
                let mid = lo + ((hi - lo) >> 1)
                var lineStart = mid
                while lineStart > 0 && buf[lineStart - 1] != 0x0A {
                    lineStart -= 1
                }
                if lineStart >= n { break }

                var lineEnd = mid
                while lineEnd < n && buf[lineEnd] != 0x0A {
                    lineEnd += 1
                }

                var cmp = 0
                var p = lineStart
                var k = 0
                while p < lineEnd && buf[p] != 0x09 && k < kCount {
                    let b = buf[p]
                    let kb = keyBytes[k]
                    if b != kb {
                        cmp = (b < kb) ? -1 : 1
                        break
                    }
                    p += 1
                    k += 1
                }

                if cmp == 0 {
                    let atTab = (p >= lineEnd || buf[p] == 0x09)
                    if atTab && k == kCount {
                        guard p < lineEnd && buf[p] == 0x09 else { return nil }
                        let csvStart = p + 1
                        var tab2 = csvStart
                        while tab2 < lineEnd && buf[tab2] != 0x09 {
                            tab2 += 1
                        }
                        guard tab2 > csvStart else { return nil }
                        let csvStr = String(decoding: buf[csvStart..<tab2], as: UTF8.self)
                        let baseFreq: Int
                        if tab2 + 1 < lineEnd {
                            let freqStr = String(decoding: buf[(tab2 + 1)..<lineEnd], as: UTF8.self)
                            baseFreq = Int(freqStr) ?? 100
                        } else {
                            baseFreq = 100
                        }
                        let parts = csvStr.split(separator: ",")
                        return parts.enumerated().map { idx, sub in
                            let decayedFreq = max(10, baseFreq - idx * max(10, baseFreq / 10))
                            return LexiconWordEntry(word: String(sub), pinyin: pinyin, frequency: decayedFreq)
                        }
                    } else if atTab {
                        cmp = -1
                    } else {
                        cmp = 1
                    }
                }

                if cmp < 0 {
                    lo = lineEnd + 1
                } else {
                    hi = lineStart
                }
            }
            return nil
        }
    }

    public func words(forInitials initials: String) -> [LexiconWordEntry] {
        phraseLock.lock()
        let list = initialsIndex[initials] ?? []
        phraseLock.unlock()
        return list
    }

    /// Matches 2..4 syllable inputs containing full syllables + partial/initial syllables
    /// (e.g. `["hen","duo","c"]` -> 很多次/很多词, `["wo","xiang","d"]` -> 我想打/我想的, `["wei","shen","m"]` -> 为什么),
    /// plus soft flat/retroflex (`c↔ch`, `s↔sh`, `z↔zh`) recovery!
    public func wordsMatchingMixedSyllables(
        _ typedSyllables: [String],
        allowSoftRetroflex: Bool = true
    ) -> [(entry: LexiconWordEntry, isExactPrefix: Bool)] {
        guard typedSyllables.count >= 2 && typedSyllables.count <= 4 else { return [] }
        var initials = ""
        initials.reserveCapacity(typedSyllables.count)
        for s in typedSyllables {
            guard let first = s.first else { return [] }
            initials.append(first)
        }
        phraseLock.lock()
        let bucket = initialsIndex[initials] ?? []
        phraseLock.unlock()
        guard !bucket.isEmpty else { return [] }

        var matches: [(entry: LexiconWordEntry, isExactPrefix: Bool)] = []
        for entry in bucket {
            let parts = entry.pinyin.split(separator: " ")
            guard parts.count == typedSyllables.count else { continue }
            var allExact = true
            var allCompatible = true
            for (candSub, typed) in zip(parts, typedSyllables) {
                if candSub.hasPrefix(typed) {
                    continue
                }
                allExact = false
                if allowSoftRetroflex && Self.isSoftRetroflexPrefix(candidate: candSub, typed: typed) {
                    continue
                }
                allCompatible = false
                break
            }
            if allCompatible {
                matches.append((entry, allExact))
            }
        }
        matches.sort { lhs, rhs in
            if lhs.isExactPrefix != rhs.isExactPrefix { return lhs.isExactPrefix }
            return lhs.entry.frequency > rhs.entry.frequency
        }
        return matches
    }

    private static func isSoftRetroflexPrefix(candidate: Substring, typed: String) -> Bool {
        guard let first = typed.first, first == "c" || first == "s" || first == "z" else { return false }
        if typed.count >= 2 && typed.dropFirst().first == "h" {
            let alt = String(first) + typed.dropFirst(2)
            return candidate.hasPrefix(alt)
        } else {
            let alt = String(first) + "h" + typed.dropFirst()
            return candidate.hasPrefix(alt)
        }
    }

    public func zhBigramNexts(for prev: String) -> [BigramEntry] {
        guard let csv = zhBigramsCSV[prev] else { return [] }
        return csv.split(separator: ",").enumerated().map { idx, sub in
            BigramEntry(next: String(sub), weight: max(1500, 10000 - idx * 950))
        }
    }

    public func enBigramNexts(for prev: String) -> [BigramEntry] {
        guard let csv = enBigramsCSV[prev.lowercased()] else { return [] }
        return csv.split(separator: ",").enumerated().map { idx, sub in
            BigramEntry(next: String(sub), weight: max(1500, 10000 - idx * 950))
        }
    }

    public func emojiSuggestions(for token: String) -> [String] {
        guard let csv = emojiCSVMap[token] ?? emojiCSVMap[token.lowercased()] else { return [] }
        return csv.split(separator: ",").map { String($0) }
    }

    public func hotEnglishExact(for key: String) -> String? {
        hotEnglishMap[key.lowercased()]
    }

    public func hotEnglishPrefixMatches(prefix: String, limit: Int = 3) -> [String] {
        let lower = prefix.lowercased()
        guard lower.count >= 2 else { return [] }
        var result: [String] = []
        if let exact = hotEnglishMap[lower] {
            result.append(exact)
        }
        for key in hotEnglishKeysSorted where key.hasPrefix(lower) && key != lower {
            if let display = hotEnglishMap[key] {
                result.append(display)
                if result.count >= limit { break }
            }
        }
        return result
    }

    public func syllablesWithPrefix(_ prefix: String, limit: Int = 6) -> [String] {
        guard !prefix.isEmpty else { return [] }
        var result: [String] = []
        if validSyllables.contains(prefix) {
            result.append(prefix)
        }
        var lo = 0
        var hi = sortedSyllables.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if sortedSyllables[mid] < prefix {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var idx = lo
        while idx < sortedSyllables.count && result.count < limit {
            let syl = sortedSyllables[idx]
            if !syl.hasPrefix(prefix) { break }
            if syl != prefix { result.append(syl) }
            idx += 1
        }
        return result
    }

    public func englishCompletions(prefix: String, limit: Int = 12) -> [(word: String, frequency: Int)] {
        let lower = prefix.lowercased()
        guard !lower.isEmpty, !enSortedWords.isEmpty else { return [] }

        var lo = 0
        var hi = enSortedWords.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if enSortedWords[mid] < lower {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        var collected: [(word: String, frequency: Int)] = []
        var idx = lo
        while idx < enSortedWords.count && collected.count < 140 {
            let w = enSortedWords[idx]
            if !w.hasPrefix(lower) { break }
            let freq = enFrequencyMap[w] ?? 100
            collected.append((w, freq))
            idx += 1
        }

        collected.sort { lhs, rhs in
            if lhs.word == lower && rhs.word != lower { return true }
            if rhs.word == lower && lhs.word != lower { return false }
            if lhs.frequency != rhs.frequency { return lhs.frequency > rhs.frequency }
            return lhs.word.count < rhs.word.count
        }
        return collected.count > limit ? Array(collected.prefix(limit)) : collected
    }

    public func englishWordFrequency(_ word: String) -> Int? {
        enFrequencyMap[word.lowercased()]
    }

    // MARK: - Loaders

    private func loadZhSingle(bundle: Bundle) {
        guard let content = readResource("zh_single", ext: "tsv", bundle: bundle) else { return }
        var singles: [String: [String]] = [:]
        singles.reserveCapacity(430)
        var valid = Set<String>()
        valid.reserveCapacity(430)

        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let py = String(parts[0])
            singles[py] = parts[1].map { String($0) }
            valid.insert(py)
        }
        singleChars = singles
        validSyllables = valid
    }

    private func loadZhWordsAsync(bundle: Bundle) {
        guard let content = readResource("zh_words", ext: "tsv", bundle: bundle) else { return }
        var map: [String: (csv: String, freq: Int)] = [:]
        var initMap: [String: [LexiconWordEntry]] = [:]
        map.reserveCapacity(115000)

        var lineIdx = 0
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard parts.count >= 3 else { continue }
            let py = String(parts[0])
            let wordsCSV = String(parts[1])
            let freq = Int(parts[2]) ?? 100
            map[py] = (wordsCSV, freq)

            if lineIdx < 42000 {
                var initials = ""
                var sylCount = 0
                for syl in py.split(separator: " ") {
                    if let first = syl.first { initials.append(first) }
                    sylCount += 1
                }
                if sylCount >= 2 && sylCount <= 4 {
                    var arr = initMap[initials] ?? []
                    if arr.count < 16 {
                        for (wIdx, wordSub) in wordsCSV.split(separator: ",").prefix(2).enumerated() {
                            if arr.count >= 16 { break }
                            let decayed = max(10, freq - wIdx * max(50, freq / 10))
                            arr.append(LexiconWordEntry(word: String(wordSub), pinyin: py, frequency: decayed))
                        }
                        initMap[initials] = arr
                    }
                }
            }
            lineIdx += 1
        }

        phraseLock.lock()
        wordsByPinyin = map
        initialsIndex = initMap
        phraseLock.unlock()
    }

    private func loadEnWords(bundle: Bundle) {
        guard let content = readResource("en_words", ext: "tsv", bundle: bundle) else { return }
        var freqMap: [String: Int] = [:]
        freqMap.reserveCapacity(10800)
        var words: [String] = []
        words.reserveCapacity(10800)

        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard parts.count >= 2, let freq = Int(parts[1]) else { continue }
            let w = String(parts[0]).lowercased()
            if freqMap[w] == nil { words.append(w) }
            freqMap[w] = max(freqMap[w] ?? 0, freq)
        }
        // Ensure all hot tech terms are also searchable in English mode
        for key in hotEnglishKeysSorted {
            if freqMap[key] == nil { words.append(key) }
            freqMap[key] = max(freqMap[key] ?? 0, 19500)
        }
        words.sort()
        enSortedWords = words
        enFrequencyMap = freqMap
    }

    private func loadHotEnglish(bundle: Bundle) {
        guard let content = readResource("hot_en", ext: "tsv", bundle: bundle) else { return }
        var map: [String: String] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            map[String(parts[0]).lowercased()] = String(parts[1])
        }
        hotEnglishMap = map
        hotEnglishKeysSorted = map.keys.sorted()
    }

    private func loadCompactMap(resourceName: String, bundle: Bundle, into target: inout [String: String]) {
        guard let content = readResource(resourceName, ext: "tsv", bundle: bundle) else { return }
        var map: [String: String] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            map[String(parts[0])] = String(parts[1])
        }
        target = map
    }

    private func readResource(_ name: String, ext: String, bundle: Bundle) -> String? {
        if let url = bundle.url(forResource: name, withExtension: ext)
            ?? Bundle.main.url(forResource: name, withExtension: ext) {
            return try? String(contentsOf: url, encoding: .utf8)
        }
        return nil
    }
}
