import Foundation

public struct PinyinSegmentation {
    /// Decoded syllables or partial initials (e.g. ["jin", "tian"] or ["j", "t"]).
    public let syllables: [String]
    /// Number of raw characters in `composingText` consumed after each syllable index (cumulative).
    public let cumulativeRawLengths: [Int]
    /// Formatted string shown above the candidate bar (e.g. "jin'tian").
    public let displayText: String
    /// Whether the last token is an incomplete syllable prefix.
    public let hasTrailingPartial: Bool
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
        let lower = rawInput.lowercased()
        guard !lower.isEmpty else {
            return PinyinSegmentation(syllables: [], cumulativeRawLengths: [], displayText: "", hasTrailingPartial: false)
        }
        if scheme.isShuangpin {
            return segmentShuangpin(lower, scheme: scheme)
        } else {
            return segmentFullPinyin(lower)
        }
    }

    private func segmentFullPinyin(_ input: String) -> PinyinSegmentation {
        let chars = Array(input)
        let n = chars.count
        var allSyllables: [String] = []
        var cumulativeLengths: [Int] = []
        var displayParts: [String] = []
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
            displayParts.append(contentsOf: chunkSyls)
            hasPartial = chunkPartial

            // If a separator immediately follows this chunk, absorb it into the last cumulative length
            if chunkEnd < n && chars[chunkEnd] == "'" && !cumulativeLengths.isEmpty {
                cumulativeLengths[cumulativeLengths.count - 1] = chunkEnd + 1
            }
            idx = chunkEnd + 1
        }

        return PinyinSegmentation(
            syllables: allSyllables,
            cumulativeRawLengths: cumulativeLengths,
            displayText: displayParts.joined(separator: "'"),
            hasTrailingPartial: hasPartial
        )
    }

    /// Optimal DP segmentation minimizing syllable count while preferring valid full syllables.
    private func dpSegmentChunk(_ chars: [Character], baseOffset: Int) -> ([String], [Int], Bool) {
        let m = chars.count
        guard m > 0 else { return ([], [], false) }

        // dp[i] = (penaltyScore, prevIndex, syllableString, isPartial)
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
                    // Prefer longer complete syllables (lower score is better)
                    let cost = 10 - min(len, 6)
                    if dpScore[i] + cost < dpScore[i + len] {
                        dpScore[i + len] = dpScore[i] + cost
                        dpPrev[i + len] = i
                        dpSyl[i + len] = sub
                        dpPartial[i + len] = false
                    }
                    matchedAny = true
                } else if (i + len == m) && validPrefixes.contains(sub) {
                    // Valid trailing prefix (user mid-typing a syllable)
                    let cost = 22 - min(len, 5)
                    if dpScore[i] + cost < dpScore[i + len] {
                        dpScore[i + len] = dpScore[i] + cost
                        dpPrev[i + len] = i
                        dpSyl[i + len] = sub
                        dpPartial[i + len] = true
                    }
                    matchedAny = true
                } else if len == 1 && isInitialLetter(chars[i]) {
                    // Single initial consonant for 简拼 (e.g. "j" + "t" -> 今天)
                    let cost = 30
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
                let cost = 50
                if dpScore[i] + cost < dpScore[i + 1] {
                    dpScore[i + 1] = dpScore[i] + cost
                    dpPrev[i + 1] = i
                    dpSyl[i + 1] = sub
                    dpPartial[i + 1] = true
                }
            }
        }

        // Backtrack
        var syls: [String] = []
        var cumLens: [Int] = []
        var cur = m
        let trailingPartial = dpPartial[m]
        while cur > 0 && dpPrev[cur] >= 0 {
            syls.append(dpSyl[cur])
            cumLens.append(baseOffset + cur)
            cur = dpPrev[cur]
        }
        syls.reverse()
        cumLens.reverse()
        return (syls, cumLens, trailingPartial)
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
                if i < n && chars[i] == "'" {
                    i += 1
                }
                cumLens.append(i)
            } else {
                let prefix = ShuangpinMapper.initialPrefix(for: chars[i], scheme: scheme)
                syllables.append(prefix)
                i += 1
                cumLens.append(i)
                hasPartial = true
            }
        }

        return PinyinSegmentation(
            syllables: syllables,
            cumulativeRawLengths: cumLens,
            displayText: syllables.joined(separator: "'"),
            hasTrailingPartial: hasPartial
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

    /// Generates fuzzy syllable variants (zh/z, ch/c, sh/s, n/l, an/ang, en/eng, in/ing).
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
                let rest = String(syllable.dropFirst(from.count))
                addIfValid(to + rest)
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
                    let stem = String(base.dropLast(from.count))
                    addIfValid(stem + to)
                }
            }
        }

        return variants
    }
}
