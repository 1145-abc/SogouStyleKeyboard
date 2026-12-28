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
