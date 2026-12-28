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

/// Compact prefix Trie for O(L) English word completion lookups.
private final class EnglishTrieNode {
    var children: [Character: EnglishTrieNode] = [:]
    var word: String?
    var frequency: Int = 0
}

public final class LexiconStore {
    public static let shared = LexiconStore()

    public private(set) var singleChars: [String: [String]] = [:]
    public private(set) var validSyllables: Set<String> = []
    public private(set) var wordsByPinyin: [String: [LexiconWordEntry]] = [:]
    public private(set) var wordsByInitials: [String: [LexiconWordEntry]] = [:]
    public private(set) var zhBigrams: [String: [BigramEntry]] = [:]
    public private(set) var enBigrams: [String: [BigramEntry]] = [:]
    private let englishRoot = EnglishTrieNode()
    private var englishExactMap: [String: Int] = [:]
    private var sortedSyllables: [String] = []
    private var isLoaded = false
    private let loadLock = NSLock()

    private init() {
        loadIfNeeded()
    }

    public func loadIfNeeded() {
        loadLock.lock()
        defer { loadLock.unlock() }
        guard !isLoaded else { return }
        isLoaded = true

        let bundle = Bundle(for: LexiconStore.self)
        loadZhSingle(bundle: bundle)
        loadZhWords(bundle: bundle)
        loadBigrams(resourceName: "zh_bigrams", bundle: bundle, into: &zhBigrams)
        loadEnWords(bundle: bundle)
        loadBigrams(resourceName: "en_bigrams", bundle: bundle, into: &enBigrams)
        sortedSyllables = validSyllables.sorted()
    }

    public func syllablesWithPrefix(_ prefix: String, limit: Int = 6) -> [String] {
        guard !prefix.isEmpty else { return [] }
        var result: [String] = []
        if validSyllables.contains(prefix) {
            result.append(prefix)
        }
        for syl in sortedSyllables {
            if syl.hasPrefix(prefix) && syl != prefix {
                result.append(syl)
                if result.count >= limit { break }
            }
        }
        return result
    }

    public func englishCompletions(prefix: String, limit: Int = 12) -> [(word: String, frequency: Int)] {
        let lower = prefix.lowercased()
        guard !lower.isEmpty else { return [] }

        var node = englishRoot
        for ch in lower {
            guard let next = node.children[ch] else {
                return []
            }
            node = next
        }

        var collected: [(word: String, frequency: Int)] = []
        collectWords(from: node, into: &collected, cap: 80)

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
        englishExactMap[word.lowercased()]
    }

    private func collectWords(from node: EnglishTrieNode, into list: inout [(word: String, frequency: Int)], cap: Int) {
        if list.count >= cap { return }
        if let w = node.word {
            list.append((w, node.frequency))
        }
        for child in node.children.values {
            collectWords(from: child, into: &list, cap: cap)
            if list.count >= cap { return }
        }
    }

    private func insertEnglishWord(_ word: String, frequency: Int) {
        englishExactMap[word] = max(englishExactMap[word] ?? 0, frequency)
        var node = englishRoot
        for ch in word {
            if let next = node.children[ch] {
                node = next
            } else {
                let created = EnglishTrieNode()
                node.children[ch] = created
                node = created
            }
        }
        node.word = word
        node.frequency = max(node.frequency, frequency)
    }

    private func loadZhSingle(bundle: Bundle) {
        guard let content = readResource("zh_single", ext: "tsv", bundle: bundle) else { return }
        content.enumerateLines { line, _ in
            guard !line.isEmpty else { return }
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { return }
            let py = String(parts[0])
            let chars = parts[1].map { String($0) }
            self.singleChars[py] = chars
            self.validSyllables.insert(py)
        }
    }

    private func loadZhWords(bundle: Bundle) {
        guard let content = readResource("zh_words", ext: "tsv", bundle: bundle) else { return }
        content.enumerateLines { line, _ in
            guard !line.isEmpty else { return }
            let parts = line.split(separator: "\t")
            guard parts.count >= 3, let freq = Int(parts[2]) else { return }
            let py = String(parts[0])
            let word = String(parts[1])
            let entry = LexiconWordEntry(word: word, pinyin: py, frequency: freq)
            self.wordsByPinyin[py, default: []].append(entry)

            let initials = py.split(separator: " ").compactMap { $0.first }.map { String($0) }.joined()
            if initials.count >= 2 {
                self.wordsByInitials[initials, default: []].append(entry)
            }
        }
    }

    private func loadEnWords(bundle: Bundle) {
        guard let content = readResource("en_words", ext: "tsv", bundle: bundle) else { return }
        content.enumerateLines { line, _ in
            guard !line.isEmpty else { return }
            let parts = line.split(separator: "\t")
            guard parts.count >= 2, let freq = Int(parts[1]) else { return }
            let word = String(parts[0]).lowercased()
            self.insertEnglishWord(word, frequency: freq)
        }
    }

    private func loadBigrams(resourceName: String, bundle: Bundle, into target: inout [String: [BigramEntry]]) {
        guard let content = readResource(resourceName, ext: "tsv", bundle: bundle) else { return }
        for line in content.split(whereSeparator: \.isNewline) {
            guard !line.isEmpty else { continue }
            let parts = line.split(separator: "\t")
            guard parts.count >= 3, let weight = Int(parts[2]) else { continue }
            let prev = String(parts[0])
            let next = String(parts[1])
            target[prev, default: []].append(BigramEntry(next: next, weight: weight))
        }
    }

    private func readResource(_ name: String, ext: String, bundle: Bundle) -> String? {
        if let url = bundle.url(forResource: name, withExtension: ext)
            ?? Bundle.main.url(forResource: name, withExtension: ext) {
            return try? String(contentsOf: url, encoding: .utf8)
        }
        return nil
    }
}
