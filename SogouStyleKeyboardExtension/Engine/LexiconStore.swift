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

/// Memory-lean, high-speed lexicon store built for iOS Keyboard Extension (~8 MB RAM total):
/// - 8,105 Chinese single characters (414 syllables)
/// - 36,000 high-frequency Chinese phrases (rime-ice base) stored compactly as CSV strings
/// - 6,300+ Chinese & English bigram triggers (35,000+ next-word & punctuation pairs)
/// - 10,000+ English words indexed via sorted binary-search array (0.02ms prefix lookup)
public final class LexiconStore {
    public static let shared = LexiconStore()

    public private(set) var singleChars: [String: [String]] = [:]
    public private(set) var validSyllables: Set<String> = []
    private var sortedSyllables: [String] = []

    // Compact storage: pinyin -> "词1,词2,词3" and top frequency
    private var wordsCSVByPinyin: [String: String] = [:]
    private var wordsFreqByPinyin: [String: Int] = [:]
    // Initials index for top high-frequency phrases (e.g. "jt" -> [("今天", "jin tian", freq)])
    private var initialsIndex: [String: [LexiconWordEntry]] = [:]

    // Compact bigrams: prev -> "下词1,下词2,..."
    private var zhBigramsCSV: [String: String] = [:]
    private var enBigramsCSV: [String: String] = [:]

    // English words: sorted array for O(log N) prefix search + exact frequency map
    private var enSortedWords: [String] = []
    private var enFrequencyMap: [String: Int] = [:]

    private let loadLock = NSLock()
    private let phraseLock = NSLock()
    private var isCoreLoaded = false
    private var isPhrasesLoaded = false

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
        // Fast synchronous core (< 12ms)
        loadZhSingle(bundle: bundle)
        loadCompactBigrams(resourceName: "zh_bigrams", bundle: bundle, into: &zhBigramsCSV)
        loadCompactBigrams(resourceName: "en_bigrams", bundle: bundle, into: &enBigramsCSV)
        loadEnWords(bundle: bundle)
        sortedSyllables = validSyllables.sorted()

        // Load 36k Chinese phrases asynchronously on high-priority queue (~30ms) so keyboard appears with 0ms lag
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.loadZhWordsAsync(bundle: bundle)
        }
    }

    public func words(forPinyin pinyin: String) -> [LexiconWordEntry]? {
        phraseLock.lock()
        let csv = wordsCSVByPinyin[pinyin]
        let baseFreq = wordsFreqByPinyin[pinyin] ?? 1000
        phraseLock.unlock()
        guard let csv = csv else { return nil }

        let parts = csv.split(separator: ",")
        return parts.enumerated().map { idx, sub in
            let decayedFreq = max(10, baseFreq - idx * max(50, baseFreq / 10))
            return LexiconWordEntry(word: String(sub), pinyin: pinyin, frequency: decayedFreq)
        }
    }

    public func words(forInitials initials: String) -> [LexiconWordEntry] {
        phraseLock.lock()
        let list = initialsIndex[initials] ?? []
        phraseLock.unlock()
        return list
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

    public func syllablesWithPrefix(_ prefix: String, limit: Int = 6) -> [String] {
        guard !prefix.isEmpty else { return [] }
        var result: [String] = []
        if validSyllables.contains(prefix) {
            result.append(prefix)
        }
        // Binary search lower bound in sortedSyllables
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

    /// O(log N) binary-search prefix lookup over 10,000+ English words.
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
        let scanCap = 140
        while idx < enSortedWords.count && collected.count < scanCap {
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
        if collected.count > limit {
            return Array(collected.prefix(limit))
        }
        return collected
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
        var csvMap: [String: String] = [:]
        var freqMap: [String: Int] = [:]
        var initMap: [String: [LexiconWordEntry]] = [:]
        csvMap.reserveCapacity(32000)
        freqMap.reserveCapacity(32000)

        var lineIdx = 0
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard parts.count >= 3 else { continue }
            let py = String(parts[0])
            let wordsCSV = String(parts[1])
            let freq = Int(parts[2]) ?? 100
            csvMap[py] = wordsCSV
            freqMap[py] = freq

            // Index initials for the top 7,000 highest-frequency phrases for instant 简拼 (e.g. jt -> 今天)
            if lineIdx < 7000 {
                var initials = ""
                var sylCount = 0
                for syl in py.split(separator: " ") {
                    if let first = syl.first { initials.append(first) }
                    sylCount += 1
                }
                if sylCount >= 2 && sylCount <= 4 {
                    if let firstWord = wordsCSV.split(separator: ",", maxSplits: 1).first {
                        var arr = initMap[initials] ?? []
                        if arr.count < 8 {
                            arr.append(LexiconWordEntry(word: String(firstWord), pinyin: py, frequency: freq))
                            initMap[initials] = arr
                        }
                    }
                }
            }
            lineIdx += 1
        }

        phraseLock.lock()
        wordsCSVByPinyin = csvMap
        wordsFreqByPinyin = freqMap
        initialsIndex = initMap
        isPhrasesLoaded = true
        phraseLock.unlock()
    }

    private func loadEnWords(bundle: Bundle) {
        guard let content = readResource("en_words", ext: "tsv", bundle: bundle) else { return }
        var freqMap: [String: Int] = [:]
        freqMap.reserveCapacity(10500)
        var words: [String] = []
        words.reserveCapacity(10500)

        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard parts.count >= 2, let freq = Int(parts[1]) else { continue }
            let w = String(parts[0]).lowercased()
            if freqMap[w] == nil {
                words.append(w)
            }
            freqMap[w] = max(freqMap[w] ?? 0, freq)
        }
        words.sort()
        enSortedWords = words
        enFrequencyMap = freqMap
    }

    private func loadCompactBigrams(resourceName: String, bundle: Bundle, into target: inout [String: String]) {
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
