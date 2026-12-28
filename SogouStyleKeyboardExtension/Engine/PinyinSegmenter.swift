import Foundation

public struct PinyinSegmentation: Equatable {
    public let syllables: [String]
    public let cumulativeRawLengths: [Int]
    public let displayText: String
    public let hasTrailingPartial: Bool
    /// True if every syllable is a complete valid Mandarin syllable (not a 1-letter broken leftover).
    public let isAllCompleteValid: Bool
}

public final class PinyinSegmenter {
    private let validSyllables: Set<String>
    private let validPrefixes: Set<String>

    public init(validSyllables: Set<String>) {
        self.validSyllables = validSyllables
        var prefixes = Set<String>()
        for syl in validSyllables {
            var current = ""
            for ch in syl {
                current.append(ch)
                prefixes.insert(current)
            }
        }
        self.validPrefixes = prefixes
    }

    public func segment(_ rawInput: String, scheme: PinyinInputScheme) -> PinyinSegmentation {
        return allTopSegmentations(rawInput, scheme: scheme, maxPaths: 1).first
            ?? PinyinSegmentation(syllables: [], cumulativeRawLengths: [], displayText: "", hasTrailingPartial: false, isAllCompleteValid: false)
    }

    /// Returns up to `maxPaths` valid pinyin segmentations (resolving ambiguities like
    /// `changan` -> ["chang","an"] & ["chan","gan"], `fangan` -> ["fang","an"] & ["fan","gan"],
    /// `xian` -> ["xian"] & ["xi","an"]).
    public func allTopSegmentations(_ rawInput: String, scheme: PinyinInputScheme, maxPaths: Int = 3) -> [PinyinSegmentation] {
        var lower = rawInput.lowercased()
        guard !lower.isEmpty else { return [] }
        if scheme.isShuangpin {
            return [segmentShuangpin(lower, scheme: scheme)]
        }
        // Default canonical spelling uses `lue`/`nue` while transparently accepting `lve`/`nve`!
        if lower.contains("v") {
            lower = lower.replacingOccurrences(of: "lve", with: "lue")
                .replacingOccurrences(of: "nve", with: "nue")
        }

        let primary = segmentFullPinyinDP(lower)
        var results: [PinyinSegmentation] = [primary]

        // Only run multi-path search on clean inputs without explicit apostrophes up to 14 chars
        if maxPaths > 1 && !lower.contains("'") && lower.count >= 3 && lower.count <= 14 {
            let chars = Array(lower)
            var altPaths: [([String], [Int])] = []
            collectValidPaths(
                chars: chars,
                start: 0,
                currentSyls: [],
                currentLens: [],
                maxSyllables: max(primary.syllables.count + 1, 4),
                results: &altPaths,
                cap: 6
            )
            // Sort by fewest syllables first, then prefer longer first syllable
            altPaths.sort { lhs, rhs in
                if lhs.0.count != rhs.0.count { return lhs.0.count < rhs.0.count }
                return (lhs.0.first?.count ?? 0) > (rhs.0.first?.count ?? 0)
            }
            for (syls, lens) in altPaths {
                let disp = syls.joined(separator: "'")
                if !results.contains(where: { $0.syllables == syls }) {
                    results.append(PinyinSegmentation(
                        syllables: syls,
                        cumulativeRawLengths: lens,
                        displayText: disp,
                        hasTrailingPartial: false,
                        isAllCompleteValid: true
                    ))
                    if results.count >= maxPaths { break }
                }
            }
        }
        return results
    }

    private func collectValidPaths(
        chars: [Character],
        start: Int,
        currentSyls: [String],
        currentLens: [Int],
        maxSyllables: Int,
        results: inout [([String], [Int])],
        cap: Int
    ) {
        if results.count >= cap { return }
        if start == chars.count {
            if !currentSyls.isEmpty {
                results.append((currentSyls, currentLens))
            }
            return
        }
        if currentSyls.count >= maxSyllables { return }

        let maxLen = min(6, chars.count - start)
        for len in stride(from: maxLen, through: 1, by: -1) {
            let sub = String(chars[start..<(start + len)])
            if validSyllables.contains(sub) {
                collectValidPaths(
                    chars: chars,
                    start: start + len,
                    currentSyls: currentSyls + [sub],
                    currentLens: currentLens + [start + len],
                    maxSyllables: maxSyllables,
                    results: &results,
                    cap: cap
                )
            }
        }
    }

    private func segmentFullPinyinDP(_ input: String) -> PinyinSegmentation {
        let chars = Array(input)
        let n = chars.count
        var allSyllables: [String] = []
        var cumulativeLengths: [Int] = []
        var hasPartial = false

        var idx = 0
        while idx < n {
            if chars[idx] == "'" {
                idx += 1
                continue
            }
            var chunkEnd = idx
            while chunkEnd < n && chars[chunkEnd] != "'" {
                chunkEnd += 1
            }

            let chunk = Array(chars[idx..<chunkEnd])
            let (chunkSyls, chunkLens, chunkPartial) = dpSegmentChunk(chunk, baseOffset: idx)
            allSyllables.append(contentsOf: chunkSyls)
            cumulativeLengths.append(contentsOf: chunkLens)
            if chunkPartial { hasPartial = true }

            if chunkEnd < n && chars[chunkEnd] == "'" && !cumulativeLengths.isEmpty {
                cumulativeLengths[cumulativeLengths.count - 1] = chunkEnd + 1
            }
            idx = chunkEnd + 1
        }

        let allValid = !allSyllables.isEmpty && allSyllables.allSatisfy { validSyllables.contains($0) }
        return PinyinSegmentation(
            syllables: allSyllables,
            cumulativeRawLengths: cumulativeLengths,
            displayText: allSyllables.joined(separator: "'"),
            hasTrailingPartial: hasPartial || !allValid,
            isAllCompleteValid: allValid
        )
    }

    private func dpSegmentChunk(_ chars: [Character], baseOffset: Int) -> ([String], [Int], Bool) {
        let m = chars.count
        guard m > 0 else { return ([], [], false) }

        let inf = 1_000_000
        var dpScore = Array(repeating: inf, count: m + 1)
        var dpPrev = Array(repeating: -1, count: m + 1)
        var dpSyl = Array(repeating: "", count: m + 1)
        var dpPartial = Array(repeating: false, count: m + 1)
        dpScore[0] = 0

        for i in 0..<m {
            guard dpScore[i] < inf else { continue }
            let maxLen = min(6, m - i)
            var matchedAny = false

            for len in stride(from: maxLen, through: 1, by: -1) {
                let sub = String(chars[i..<(i + len)])
                if validSyllables.contains(sub) {
                    // Strongly prefer fewer syllables (each syllable adds base cost 12)
                    let cost = 12 - min(len, 6)
                    if dpScore[i] + cost < dpScore[i + len] {
                        dpScore[i + len] = dpScore[i] + cost
                        dpPrev[i + len] = i
                        dpSyl[i + len] = sub
                        dpPartial[i + len] = false
                    }
                    matchedAny = true
                } else if (i + len == m) && validPrefixes.contains(sub) {
                    let cost = 24 - min(len, 5)
                    if dpScore[i] + cost < dpScore[i + len] {
                        dpScore[i + len] = dpScore[i] + cost
                        dpPrev[i + len] = i
                        dpSyl[i + len] = sub
                        dpPartial[i + len] = true
                    }
                    matchedAny = true
                } else if len == 1 && isInitialLetter(chars[i]) {
                    let cost = 35
                    if dpScore[i] + cost < dpScore[i + 1] {
                        dpScore[i + 1] = dpScore[i] + cost
                        dpPrev[i + 1] = i
                        dpSyl[i + 1] = sub
                        dpPartial[i + 1] = true
                    }
                    matchedAny = true
                }
            }

            if !matchedAny {
                let sub = String(chars[i])
                let cost = 55
                if dpScore[i] + cost < dpScore[i + 1] {
                    dpScore[i + 1] = dpScore[i] + cost
                    dpPrev[i + 1] = i
                    dpSyl[i + 1] = sub
                    dpPartial[i + 1] = true
                }
            }
        }

        var syls: [String] = []
        var cumLens: [Int] = []
        var cur = m
        var anyPartial = false
        while cur > 0 && dpPrev[cur] >= 0 {
            if dpPartial[cur] { anyPartial = true }
            syls.append(dpSyl[cur])
            cumLens.append(baseOffset + cur)
            cur = dpPrev[cur]
        }
        syls.reverse()
        cumLens.reverse()
        return (syls, cumLens, anyPartial)
    }

    private func segmentShuangpin(_ input: String, scheme: PinyinInputScheme) -> PinyinSegmentation {
        let chars = Array(input)
        let n = chars.count
        var syllables: [String] = []
        var cumLens: [Int] = []
        var hasPartial = false

        var i = 0
        while i < n {
            if chars[i] == "'" {
                i += 1
                continue
            }
            if i + 1 < n && chars[i + 1] != "'" {
                let decoded = ShuangpinMapper.decodePair(chars[i], chars[i + 1], scheme: scheme, validSyllables: validSyllables)
                if let firstValid = decoded.first {
                    syllables.append(firstValid)
                } else {
                    syllables.append(String([chars[i], chars[i + 1]]))
                    hasPartial = true
                }
                i += 2
                if i < n && chars[i] == "'" { i += 1 }
                cumLens.append(i)
            } else {
                let prefix = ShuangpinMapper.initialPrefix(for: chars[i], scheme: scheme)
                syllables.append(prefix)
                i += 1
                cumLens.append(i)
                hasPartial = true
            }
        }

        let allValid = !syllables.isEmpty && !hasPartial && syllables.allSatisfy { validSyllables.contains($0) }
        return PinyinSegmentation(
            syllables: syllables,
            cumulativeRawLengths: cumLens,
            displayText: syllables.joined(separator: "'"),
            hasTrailingPartial: hasPartial,
            isAllCompleteValid: allValid
        )
    }

    private func isInitialLetter(_ ch: Character) -> Bool {
        switch ch {
        case "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "j", "q", "x", "r", "z", "c", "s", "y", "w":
            return true
        default:
            return false
        }
    }

    public func fuzzyVariants(for syllable: String) -> [String] {
        var variants: [String] = [syllable]
        func addIfValid(_ candidate: String) {
            if validSyllables.contains(candidate) && !variants.contains(candidate) {
                variants.append(candidate)
            }
        }

        let initialSwaps: [(String, String)] = [
            ("zh", "z"), ("z", "zh"),
            ("ch", "c"), ("c", "ch"),
            ("sh", "s"), ("s", "sh"),
            ("n", "l"), ("l", "n")
        ]
        for (from, to) in initialSwaps {
            if syllable.hasPrefix(from) {
                addIfValid(to + String(syllable.dropFirst(from.count)))
            }
        }

        let currentList = variants
        let finalSwaps: [(String, String)] = [
            ("ang", "an"), ("an", "ang"),
            ("eng", "en"), ("en", "eng"),
            ("ing", "in"), ("in", "ing")
        ]
        for base in currentList {
            for (from, to) in finalSwaps {
                if base.hasSuffix(from) {
                    addIfValid(String(base.dropLast(from.count)) + to)
                }
            }
        }
        return variants
    }
}
