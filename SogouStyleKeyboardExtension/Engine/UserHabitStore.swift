import Foundation

/// Persists personal unigram frequencies, bigram transitions, and user-learned vocabulary locally.
/// Uses debounced background JSON persistence so typing never blocks the main thread.
public final class UserHabitStore {
    public static let shared = UserHabitStore()

    public struct HabitStat: Codable {
        public var count: Int
        public var lastUsed: TimeInterval
    }

    private struct Snapshot: Codable {
        var unigrams: [String: HabitStat] = [:]
        var bigrams: [String: [String: HabitStat]] = [:]
        var customPinyinWords: [String: [String]] = [:]
        var customEnglishWords: [String: HabitStat] = [:]
        var typoCorrections: [String: [String: HabitStat]] = [:]
        var keyConfusions: [String: [String: HabitStat]] = [:]

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            unigrams = (try? c.decodeIfPresent([String: HabitStat].self, forKey: .unigrams)) ?? [:]
            bigrams = (try? c.decodeIfPresent([String: [String: HabitStat]].self, forKey: .bigrams)) ?? [:]
            customPinyinWords = (try? c.decodeIfPresent([String: [String]].self, forKey: .customPinyinWords)) ?? [:]
            customEnglishWords = (try? c.decodeIfPresent([String: HabitStat].self, forKey: .customEnglishWords)) ?? [:]
            typoCorrections = (try? c.decodeIfPresent([String: [String: HabitStat]].self, forKey: .typoCorrections)) ?? [:]
            keyConfusions = (try? c.decodeIfPresent([String: [String: HabitStat]].self, forKey: .keyConfusions)) ?? [:]
        }
    }

    private var snapshot = Snapshot()
    private let queue = DispatchQueue(label: "com.custom.SogouStyleKB.habitStore", qos: .utility)
    private let lock = NSLock()
    private var pendingSaveWorkItem: DispatchWorkItem?

    private var storageURL: URL {
        KeyboardSettings.shared.storageContainerURL.appendingPathComponent("user_habits_v1.json")
    }

    private init() {
        loadFromDisk()
    }

    public func recordCommit(
        token: String,
        previousToken: String?,
        pinyinKey: String? = nil,
        isEnglish: Bool = false
    ) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let now = Date().timeIntervalSince1970

        lock.lock()
        // 1. Update unigram frequency
        var u = snapshot.unigrams[trimmed] ?? HabitStat(count: 0, lastUsed: now)
        u.count += 1
        u.lastUsed = now
        snapshot.unigrams[trimmed] = u

        // 2. Update bigram frequency (exact token + trailing single char for Chinese)
        if let prev = previousToken?.trimmingCharacters(in: .whitespacesAndNewlines), !prev.isEmpty {
            let normalizedPrev = isEnglish ? prev.lowercased() : prev
            let normalizedNext = isEnglish ? trimmed.lowercased() : trimmed
            if !isPunctuationOnly(normalizedPrev) {
                var nextMap = snapshot.bigrams[normalizedPrev] ?? [:]
                var stat = nextMap[normalizedNext] ?? HabitStat(count: 0, lastUsed: now)
                stat.count += 1
                stat.lastUsed = now
                nextMap[normalizedNext] = stat
                snapshot.bigrams[normalizedPrev] = pruneMapIfNeeded(nextMap, maxEntries: 24)
            }
        }

        // 3. Record custom pinyin phrase mapping
        if let py = pinyinKey, !py.isEmpty, trimmed.count >= 2 {
            var list = snapshot.customPinyinWords[py] ?? []
            if let existingIdx = list.firstIndex(of: trimmed) {
                list.remove(at: existingIdx)
            }
            list.insert(trimmed, at: 0)
            if list.count > 8 { list = Array(list.prefix(8)) }
            snapshot.customPinyinWords[py] = list
        }

        // 4. Record English personal word
        if isEnglish && trimmed.count >= 2 && trimmed.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "'") }) {
            let lower = trimmed.lowercased()
            var stat = snapshot.customEnglishWords[lower] ?? HabitStat(count: 0, lastUsed: now)
            stat.count += 1
            stat.lastUsed = now
            snapshot.customEnglishWords[lower] = stat
        }
        lock.unlock()

        scheduleDebouncedSave()
    }

    public func recordTypoCorrection(mistypedCode: String, intendedWord: String, intendedPinyin: String? = nil) {
        let code = mistypedCode.lowercased().replacingOccurrences(of: "'", with: "")
        let word = intendedWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count >= 3, code.count <= 20, !word.isEmpty else { return }
        let now = Date().timeIntervalSince1970

        lock.lock()
        var map = snapshot.typoCorrections[code] ?? [:]
        var stat = map[word] ?? HabitStat(count: 0, lastUsed: now)
        stat.count += 1
        stat.lastUsed = now
        map[word] = stat
        snapshot.typoCorrections[code] = pruneMapIfNeeded(map, maxEntries: 6)

        // Learn personal thumb-offset key confusions (e.g. frequently pressing `h` instead of `g`, `j` instead of `h`)
        if let py = intendedPinyin?.lowercased().replacingOccurrences(of: " ", with: ""),
           py.count == code.count {
            let typedArr = Array(code)
            let intendedArr = Array(py)
            var diffCount = 0
            for (t, i) in zip(typedArr, intendedArr) where t != i { diffCount += 1 }
            if diffCount >= 1 && diffCount <= 3 {
                for (t, i) in zip(typedArr, intendedArr) where t != i && TypoCorrector.areQwertyNeighbors(t, i) {
                    let tKey = String(t)
                    let iKey = String(i)
                    var cMap = snapshot.keyConfusions[tKey] ?? [:]
                    var cStat = cMap[iKey] ?? HabitStat(count: 0, lastUsed: now)
                    cStat.count += 1
                    cStat.lastUsed = now
                    cMap[iKey] = cStat
                    snapshot.keyConfusions[tKey] = pruneMapIfNeeded(cMap, maxEntries: 6)
                }
            }
        }
        lock.unlock()

        scheduleDebouncedSave()
    }

    public func preferredReplacements(for typed: Character) -> [Character] {
        let key = String(typed).lowercased()
        lock.lock()
        let map = snapshot.keyConfusions[key]
        lock.unlock()
        guard let map = map, !map.isEmpty else { return [] }
        return map
            .sorted { weightedScore($0.value) > weightedScore($1.value) }
            .compactMap { $0.key.first }
    }

    public func learnedTypoCorrections(for rawCode: String) -> [(word: String, score: Double)] {
        let code = rawCode.lowercased().replacingOccurrences(of: "'", with: "")
        guard code.count >= 3 else { return [] }
        lock.lock()
        let map = snapshot.typoCorrections[code]
        lock.unlock()
        guard let map = map else { return [] }
        return map.map { (word: $0.key, score: weightedScore($0.value) * 3500.0) }
            .sorted { $0.score > $1.score }
    }

    public func unigramBoost(for token: String) -> Double {
        lock.lock()
        let stat = snapshot.unigrams[token]
        lock.unlock()
        guard let stat = stat else { return 0 }
        return weightedScore(stat) * 180.0
    }

    public func customWords(forPinyinKey key: String) -> [String] {
        lock.lock()
        let list = snapshot.customPinyinWords[key] ?? []
        lock.unlock()
        return list
    }

    public func customEnglishMatches(prefix: String, limit: Int = 6) -> [(word: String, score: Double)] {
        let lower = prefix.lowercased()
        guard !lower.isEmpty else { return [] }
        lock.lock()
        let entries = snapshot.customEnglishWords
        lock.unlock()

        var results: [(word: String, score: Double)] = []
        for (word, stat) in entries where word.hasPrefix(lower) {
            results.append((word, weightedScore(stat) * 350.0))
        }
        results.sort { $0.score > $1.score }
        return Array(results.prefix(limit))
    }

    public func predictedNextTokens(after previousToken: String, isEnglish: Bool) -> [(next: String, score: Double)] {
        let key = isEnglish ? previousToken.lowercased() : previousToken
        lock.lock()
        let nextMap = snapshot.bigrams[key]
        lock.unlock()
        guard let nextMap = nextMap else { return [] }

        return nextMap.map { (next: $0.key, score: weightedScore($0.value) * 2800.0) }
            .sorted { $0.score > $1.score }
    }

    public func totalLearnedPairsCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return snapshot.bigrams.values.reduce(0) { $0 + $1.count }
    }

    public func exportKeyConfusions() -> [String: [String: Int]] {
        lock.lock()
        defer { lock.unlock() }
        var out: [String: [String: Int]] = [:]
        for (typed, map) in snapshot.keyConfusions {
            var inner: [String: Int] = [:]
            for (intended, stat) in map where stat.count > 0 {
                inner[intended] = stat.count
            }
            if !inner.isEmpty {
                out[typed] = inner
            }
        }
        return out
    }

    public func resetAllHabits() {
        lock.lock()
        snapshot = Snapshot()
        lock.unlock()
        queue.async { [weak self] in
            guard let self = self else { return }
            try? FileManager.default.removeItem(at: self.storageURL)
        }
    }

    private func weightedScore(_ stat: HabitStat) -> Double {
        let ageDays = max(0, (Date().timeIntervalSince1970 - stat.lastUsed) / 86400.0)
        // Smooth recency decay: recent habits stay dominant, old ones fade gracefully
        let decay = 1.0 / (1.0 + ageDays * 0.06)
        return log2(Double(stat.count) + 1.0) * (1.0 + 0.65 * decay)
    }

    private func pruneMapIfNeeded(_ map: [String: HabitStat], maxEntries: Int) -> [String: HabitStat] {
        guard map.count > maxEntries else { return map }
        let sorted = map.sorted { lhs, rhs in
            if lhs.value.count != rhs.value.count { return lhs.value.count > rhs.value.count }
            return lhs.value.lastUsed > rhs.value.lastUsed
        }
        var kept: [String: HabitStat] = [:]
        for (k, v) in sorted.prefix(maxEntries) {
            kept[k] = v
        }
        return kept
    }

    private func isPunctuationOnly(_ text: String) -> Bool {
        let puncSet = CharacterSet.punctuationCharacters.union(.symbols)
        return text.unicodeScalars.allSatisfy { puncSet.contains($0) }
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return
        }
        lock.lock()
        snapshot = decoded
        lock.unlock()
    }

    private func scheduleDebouncedSave() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.pendingSaveWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                self?.persistNow()
            }
            self.pendingSaveWorkItem = workItem
            self.queue.asyncAfter(deadline: .now() + 0.25, execute: workItem)
        }
    }

    private func persistNow() {
        lock.lock()
        var copy = snapshot
        // Keep storage compact for Keyboard Extension memory budget
        if copy.unigrams.count > 1200 {
            copy.unigrams = pruneMapIfNeeded(copy.unigrams, maxEntries: 900)
        }
        if copy.bigrams.count > 600 {
            let topKeys = copy.bigrams
                .sorted { $0.value.count > $1.value.count }
                .prefix(450)
                .map { $0.key }
            let keySet = Set(topKeys)
            copy.bigrams = copy.bigrams.filter { keySet.contains($0.key) }
        }
        snapshot = copy
        lock.unlock()

        if let data = try? JSONEncoder().encode(copy) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
