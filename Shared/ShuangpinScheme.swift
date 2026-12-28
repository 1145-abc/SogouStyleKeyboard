import Foundation

/// Decodes Shuangpin (双拼) 2-letter key pairs into valid Mandarin full-pinyin syllables.
/// Supports Xiaohe (小鹤), Ziranma (自然码), Sogou (搜狗), and Microsoft (微软).
public struct ShuangpinMapper {

    private struct Table {
        let initials: [Character: String]
        let finals: [Character: [String]]
        let zeroInitialSpecial: [String: String]
        let zeroInitialPrefix: Character?
    }

    public static func decodePair(_ first: Character, _ second: Character, scheme: PinyinInputScheme, validSyllables: Set<String>) -> [String] {
        guard scheme.isShuangpin else { return [] }
        let table = tableFor(scheme)
        let pairStr = String([first, second])

        if let special = table.zeroInitialSpecial[pairStr], validSyllables.contains(special) {
            return [special]
        }

        var results: [String] = []

        // Zero-initial rules (e.g., aa -> a, an -> an, oo -> o, ou -> ou, ee -> e, er -> er)
        if first == "a" || first == "e" || first == "o" {
            if first == second {
                let s = String(first)
                if validSyllables.contains(s) { results.append(s) }
            }
            if let candidates = table.finals[second] {
                for fin in candidates {
                    if fin.hasPrefix(String(first)) && validSyllables.contains(fin) && !results.contains(fin) {
                        results.append(fin)
                    }
                }
            }
            if validSyllables.contains(pairStr) && !results.contains(pairStr) {
                results.append(pairStr)
            }
        }

        // O-prefixed zero-initial (Sogou / Microsoft / Ziranma)
        if let zeroPrefix = table.zeroInitialPrefix, first == zeroPrefix {
            if let candidates = table.finals[second] {
                for fin in candidates where validSyllables.contains(fin) && !results.contains(fin) {
                    results.append(fin)
                }
            }
        }

        // Standard initial + final
        let initialStr: String
        if let mapped = table.initials[first] {
            initialStr = mapped
        } else if first >= "a" && first <= "z" && first != "a" && first != "e" && first != "o" {
            initialStr = String(first)
        } else {
            initialStr = ""
        }

        if !initialStr.isEmpty, let finalCandidates = table.finals[second] {
            for fin in finalCandidates {
                let combined = normalizeSyllable(initial: initialStr, final: fin)
                if validSyllables.contains(combined) && !results.contains(combined) {
                    results.append(combined)
                }
            }
        }

        return results
    }

    /// Maps a single Shuangpin key to its possible initial consonant(s) for partial/abbreviated input.
    public static func initialPrefix(for key: Character, scheme: PinyinInputScheme) -> String {
        guard scheme.isShuangpin else { return String(key) }
        let table = tableFor(scheme)
        if let mapped = table.initials[key] {
            return mapped
        }
        return String(key)
    }

    private static func normalizeSyllable(initial: String, final: String) -> String {
        // Handle v/ü normalization: j/q/x/y + v -> j/q/x/y + u; n/l + v -> nv/lv
        if final == "v" {
            if initial == "j" || initial == "q" || initial == "x" || initial == "y" {
                return initial + "u"
            }
            return initial + "v"
        }
        if final == "ve" || final == "ue" {
            if initial == "n" || initial == "l" {
                return initial + "ve"
            }
            return initial + "ue"
        }
        return initial + final
    }

    private static func tableFor(_ scheme: PinyinInputScheme) -> Table {
        switch scheme {
        case .xiaohe:
            return Table(
                initials: ["u": "sh", "i": "ch", "v": "zh"],
                finals: [
                    "q": ["iu"], "w": ["ei"], "e": ["e"], "r": ["uan"], "t": ["ue", "ve"],
                    "y": ["un"], "u": ["u"], "i": ["i"], "o": ["uo", "o"], "p": ["ie"],
                    "a": ["a"], "s": ["ong", "iong"], "d": ["ai"], "f": ["en"], "g": ["eng"],
                    "h": ["ang"], "j": ["an"], "k": ["ing", "uai"], "l": ["iang", "uang"],
                    "z": ["ou"], "x": ["ia", "ua"], "c": ["ao"], "v": ["ui", "v"],
                    "b": ["in"], "n": ["iao"], "m": ["ian"]
                ],
                zeroInitialSpecial: [
                    "aa": "a", "ai": "ai", "an": "an", "ah": "ang", "ao": "ao",
                    "ee": "e", "ei": "ei", "en": "en", "eg": "eng", "er": "er",
                    "oo": "o", "ou": "ou"
                ],
                zeroInitialPrefix: nil
            )
        case .ziranma:
            return Table(
                initials: ["u": "sh", "i": "ch", "v": "zh"],
                finals: [
                    "q": ["iu"], "w": ["ia", "ua"], "e": ["e"], "r": ["uan", "er"], "t": ["ue", "ve"],
                    "y": ["uai", "ing"], "u": ["u"], "i": ["i"], "o": ["o", "uo"], "p": ["un"],
                    "a": ["a"], "s": ["ong", "iong"], "d": ["iang", "uang"], "f": ["en"], "g": ["eng"],
                    "h": ["ang"], "j": ["an"], "k": ["ao"], "l": ["ai"],
                    "z": ["ei"], "x": ["ie"], "c": ["iao"], "v": ["ui", "v"],
                    "b": ["ou"], "n": ["in"], "m": ["ian"]
                ],
                zeroInitialSpecial: [
                    "aa": "a", "ai": "ai", "an": "an", "ah": "ang", "ao": "ao",
                    "ee": "e", "ei": "ei", "en": "en", "eg": "eng", "er": "er",
                    "oo": "o", "ou": "ou"
                ],
                zeroInitialPrefix: "o"
            )
        case .sogou:
            return Table(
                initials: ["u": "sh", "i": "ch", "v": "zh"],
                finals: [
                    "q": ["iu"], "w": ["ia", "ua"], "e": ["e"], "r": ["uan", "er"], "t": ["ue", "ve"],
                    "y": ["uai", "ing"], "u": ["u"], "i": ["i"], "o": ["o", "uo"], "p": ["un"],
                    "a": ["a"], "s": ["ong", "iong"], "d": ["iang", "uang"], "f": ["en"], "g": ["eng"],
                    "h": ["ang"], "j": ["an"], "k": ["ao"], "l": ["ai"],
                    "z": ["ei"], "x": ["ie"], "c": ["iao"], "v": ["ui", "v"],
                    "b": ["ou"], "n": ["in"], "m": ["ian"]
                ],
                zeroInitialSpecial: [
                    "oa": "a", "ol": "ai", "oj": "an", "oh": "ang", "ok": "ao",
                    "oe": "e", "oz": "ei", "of": "en", "og": "eng", "or": "er",
                    "oo": "o", "ob": "ou"
                ],
                zeroInitialPrefix: "o"
            )
        case .microsoft:
            return Table(
                initials: ["u": "sh", "i": "ch", "v": "zh"],
                finals: [
                    "q": ["iu"], "w": ["ia", "ua"], "e": ["e"], "r": ["uan", "er"], "t": ["ue"],
                    "y": ["uai", "v"], "u": ["u"], "i": ["i"], "o": ["o", "uo"], "p": ["un"],
                    "a": ["a"], "s": ["ong", "iong"], "d": ["iang", "uang"], "f": ["en"], "g": ["eng"],
                    "h": ["ang"], "j": ["an"], "k": ["ao"], "l": ["ai"],
                    "z": ["ei"], "x": ["ie"], "c": ["iao"], "v": ["ui", "ve"],
                    "b": ["ou"], "n": ["in"], "m": ["ian"], ";": ["ing"]
                ],
                zeroInitialSpecial: [
                    "oa": "a", "ol": "ai", "oj": "an", "oh": "ang", "ok": "ao",
                    "oe": "e", "oz": "ei", "of": "en", "og": "eng", "or": "er",
                    "oo": "o", "ob": "ou"
                ],
                zeroInitialPrefix: "o"
            )
        case .fullPinyin:
            return Table(initials: [:], finals: [:], zeroInitialSpecial: [:], zeroInitialPrefix: nil)
        }
    }
}
