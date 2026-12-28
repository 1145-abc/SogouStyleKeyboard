import Foundation
import CoreGraphics

/// Configurable action inspired by Hamster (仓输入法) key swipe/long-press commands.
public enum KeyCustomAction: Codable, Equatable {
    case text(String)
    case clearComposing
    case moveCursorLeft
    case moveCursorRight
    case deleteWord
    case switchHandwriting
    case toggleOverlayHandwriting
    case switchSymbols
    case switchNumpad
    case cyclePinyinScheme
    case toggleLanguage
    case dismissKeyboard
    case none

    public var displayLabel: String {
        switch self {
        case .text(let s): return s
        case .clearComposing: return "清码"
        case .moveCursorLeft: return "←"
        case .moveCursorRight: return "→"
        case .deleteWord: return "删词"
        case .switchHandwriting: return "手写"
        case .toggleOverlayHandwriting: return "叠写"
        case .switchSymbols: return "符"
        case .switchNumpad: return "123"
        case .cyclePinyinScheme: return "方案"
        case .toggleLanguage: return "中英"
        case .dismissKeyboard: return "收起"
        case .none: return ""
        }
    }

    public var commandRepresentation: String {
        switch self {
        case .text(let s): return s
        case .clearComposing: return "#clear"
        case .moveCursorLeft: return "#left"
        case .moveCursorRight: return "#right"
        case .deleteWord: return "#delword"
        case .switchHandwriting: return "#handwriting"
        case .toggleOverlayHandwriting: return "#overlay"
        case .switchSymbols: return "#symbols"
        case .switchNumpad: return "#numpad"
        case .cyclePinyinScheme: return "#scheme"
        case .toggleLanguage: return "#lang"
        case .dismissKeyboard: return "#dismiss"
        case .none: return ""
        }
    }

    public static func parse(_ raw: String) -> KeyCustomAction {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        switch trimmed.lowercased() {
        case "#clear": return .clearComposing
        case "#left": return .moveCursorLeft
        case "#right": return .moveCursorRight
        case "#delword": return .deleteWord
        case "#handwriting": return .switchHandwriting
        case "#overlay": return .toggleOverlayHandwriting
        case "#symbols": return .switchSymbols
        case "#numpad": return .switchNumpad
        case "#scheme": return .cyclePinyinScheme
        case "#lang": return .toggleLanguage
        case "#dismiss": return .dismissKeyboard
        default: return .text(raw)
        }
    }
}

public struct KeySwipeProfile: Codable, Equatable {
    public var swipeUp: KeyCustomAction
    public var swipeDown: KeyCustomAction
    public var longPress: KeyCustomAction

    public init(
        swipeUp: KeyCustomAction,
        swipeDown: KeyCustomAction = .none,
        longPress: KeyCustomAction? = nil
    ) {
        self.swipeUp = swipeUp
        self.swipeDown = swipeDown
        self.longPress = longPress ?? swipeUp
    }
}

public enum KeyboardHeightPreset: String, CaseIterable, Codable {
    case compact = "compact"
    case standard = "standard"
    case tall = "tall"

    public var displayName: String {
        switch self {
        case .compact: return "紧凑"
        case .standard: return "标准"
        case .tall: return "宽松"
        }
    }

    public var rowsHeight: CGFloat {
        switch self {
        case .compact: return 208
        case .standard: return 224
        case .tall: return 242
        }
    }
}

public struct CustomPhraseEntry: Codable, Equatable {
    public var code: String
    public var text: String

    public init(code: String, text: String) {
        self.code = code
        self.text = text
    }
}

public struct CustomBigramEntry: Codable, Equatable {
    public var trigger: String
    public var nextText: String

    public init(trigger: String, nextText: String) {
        self.trigger = trigger
        self.nextText = nextText
    }
}

public enum KeyboardColorScheme: String, CaseIterable, Codable {
    case autoGlass = "autoGlass"
    case lightGlass = "lightGlass"
    case darkGlass = "darkGlass"
    case sogouOrange = "sogouOrange"

    public var displayName: String {
        switch self {
        case .autoGlass: return "自动玻璃(白/灰)"
        case .lightGlass: return "透明白玻璃"
        case .darkGlass: return "透明灰玻璃"
        case .sogouOrange: return "搜狗暖橙"
        }
    }

    public var shortName: String {
        switch self {
        case .autoGlass: return "自动"
        case .lightGlass: return "白玻璃"
        case .darkGlass: return "灰玻璃"
        case .sogouOrange: return "暖橙"
        }
    }
}

public enum BackspaceSwipeLeftMode: String, CaseIterable, Codable {
    case slideFastDelete = "slideFastDelete"
    case deleteToPunctuation = "deleteToPunctuation"

    public var displayName: String {
        switch self {
        case .slideFastDelete: return "左滑快删(右滑恢复)"
        case .deleteToPunctuation: return "左滑删整句"
        }
    }
}

/// Complete Hamster-inspired JSON-serializable customization profile.
public struct KeyboardCustomConfig: Codable, Equatable {
    public var keyProfiles: [String: KeySwipeProfile]
    public var enableSwipeDown: Bool
    public var showTopHints: Bool
    public var showBottomHints: Bool
    public var showKeyPopup: Bool
    public var swipeThreshold: CGFloat
    public var longPressDuration: Double
    public var heightPreset: KeyboardHeightPreset
    public var colorScheme: KeyboardColorScheme
    public var candidateFontSize: CGFloat
    public var composingFontSize: CGFloat
    public var candidateBarHeight: CGFloat
    public var glassDarkness: Double // 0.15 ... 0.85
    public var handwritingHighAccuracy: Bool
    public var handwritingAutoDelay: Double
    public var backspaceSwipeMode: BackspaceSwipeLeftMode
    public var customPhrases: [CustomPhraseEntry]
    public var customBigrams: [CustomBigramEntry]

    public init(
        keyProfiles: [String: KeySwipeProfile],
        enableSwipeDown: Bool,
        showTopHints: Bool,
        showBottomHints: Bool,
        showKeyPopup: Bool,
        swipeThreshold: CGFloat,
        longPressDuration: Double,
        heightPreset: KeyboardHeightPreset,
        colorScheme: KeyboardColorScheme,
        candidateFontSize: CGFloat,
        composingFontSize: CGFloat,
        candidateBarHeight: CGFloat,
        glassDarkness: Double,
        handwritingHighAccuracy: Bool,
        handwritingAutoDelay: Double,
        backspaceSwipeMode: BackspaceSwipeLeftMode,
        customPhrases: [CustomPhraseEntry],
        customBigrams: [CustomBigramEntry]
    ) {
        self.keyProfiles = keyProfiles
        self.enableSwipeDown = enableSwipeDown
        self.showTopHints = showTopHints
        self.showBottomHints = showBottomHints
        self.showKeyPopup = showKeyPopup
        self.swipeThreshold = swipeThreshold
        self.longPressDuration = longPressDuration
        self.heightPreset = heightPreset
        self.colorScheme = colorScheme
        self.candidateFontSize = candidateFontSize
        self.composingFontSize = composingFontSize
        self.candidateBarHeight = candidateBarHeight
        self.glassDarkness = glassDarkness
        self.handwritingHighAccuracy = handwritingHighAccuracy
        self.handwritingAutoDelay = handwritingAutoDelay
        self.backspaceSwipeMode = backspaceSwipeMode
        self.customPhrases = customPhrases
        self.customBigrams = customBigrams
    }

    public init(from decoder: Decoder) throws {
        let def = KeyboardCustomConfig.defaultSogouProfile()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.keyProfiles = (try? c.decodeIfPresent([String: KeySwipeProfile].self, forKey: .keyProfiles)) ?? def.keyProfiles
        self.enableSwipeDown = (try? c.decodeIfPresent(Bool.self, forKey: .enableSwipeDown)) ?? def.enableSwipeDown
        self.showTopHints = (try? c.decodeIfPresent(Bool.self, forKey: .showTopHints)) ?? def.showTopHints
        self.showBottomHints = (try? c.decodeIfPresent(Bool.self, forKey: .showBottomHints)) ?? def.showBottomHints
        self.showKeyPopup = (try? c.decodeIfPresent(Bool.self, forKey: .showKeyPopup)) ?? def.showKeyPopup
        self.swipeThreshold = (try? c.decodeIfPresent(CGFloat.self, forKey: .swipeThreshold)) ?? def.swipeThreshold
        self.longPressDuration = (try? c.decodeIfPresent(Double.self, forKey: .longPressDuration)) ?? def.longPressDuration
        self.heightPreset = (try? c.decodeIfPresent(KeyboardHeightPreset.self, forKey: .heightPreset)) ?? def.heightPreset
        self.colorScheme = (try? c.decodeIfPresent(KeyboardColorScheme.self, forKey: .colorScheme)) ?? def.colorScheme
        self.candidateFontSize = (try? c.decodeIfPresent(CGFloat.self, forKey: .candidateFontSize)) ?? def.candidateFontSize
        self.composingFontSize = (try? c.decodeIfPresent(CGFloat.self, forKey: .composingFontSize)) ?? def.composingFontSize
        self.candidateBarHeight = (try? c.decodeIfPresent(CGFloat.self, forKey: .candidateBarHeight)) ?? def.candidateBarHeight
        self.glassDarkness = (try? c.decodeIfPresent(Double.self, forKey: .glassDarkness)) ?? def.glassDarkness
        self.handwritingHighAccuracy = (try? c.decodeIfPresent(Bool.self, forKey: .handwritingHighAccuracy)) ?? def.handwritingHighAccuracy
        self.handwritingAutoDelay = (try? c.decodeIfPresent(Double.self, forKey: .handwritingAutoDelay)) ?? def.handwritingAutoDelay
        self.backspaceSwipeMode = (try? c.decodeIfPresent(BackspaceSwipeLeftMode.self, forKey: .backspaceSwipeMode)) ?? def.backspaceSwipeMode
        self.customPhrases = (try? c.decodeIfPresent([CustomPhraseEntry].self, forKey: .customPhrases)) ?? def.customPhrases
        self.customBigrams = (try? c.decodeIfPresent([CustomBigramEntry].self, forKey: .customBigrams)) ?? def.customBigrams
    }

    public static func defaultSogouProfile() -> KeyboardCustomConfig {
        var profiles: [String: KeySwipeProfile] = [:]

        // Row 1 (Q–P): default swipeUp & longPress = 1..0; optional swipeDown handy symbols/commands
        let row1: [(String, String, KeyCustomAction)] = [
            ("q", "1", .text("!")), ("w", "2", .text("@")), ("e", "3", .text("#")),
            ("r", "4", .text("$")), ("t", "5", .text("%")), ("y", "6", .text("^")),
            ("u", "7", .text("&")), ("i", "8", .text("*")), ("o", "9", .text("(")),
            ("p", "0", .text(")"))
        ]
        for (k, up, down) in row1 {
            profiles[k] = KeySwipeProfile(swipeUp: .text(up), swipeDown: down, longPress: .text(up))
        }

        // Row 2 (A–L): default swipeUp & longPress = ~ / : ; ( ) @ “ ”
        let row2: [(String, String, KeyCustomAction)] = [
            ("a", "~", .text("、")), ("s", "/", .text("\\")), ("d", ":", .text("：")),
            ("f", ";", .text("；")), ("g", "(", .text("「")), ("h", ")", .text("」")),
            ("j", "@", .text("·")), ("k", "“", .text("《")), ("l", "”", .text("》"))
        ]
        for (k, up, down) in row2 {
            profiles[k] = KeySwipeProfile(swipeUp: .text(up), swipeDown: down, longPress: .text(up))
        }

        // Row 3 (Z–M): default swipeUp & longPress = - _ # ? ! ， 。
        let row3: [(String, String, KeyCustomAction)] = [
            ("z", "-", .moveCursorLeft), ("x", "_", .moveCursorRight), ("c", "#", .clearComposing),
            ("v", "?", .text("……")), ("b", "!", .text("—")), ("n", "，", .text(",")),
            ("m", "。", .text("."))
        ]
        for (k, up, down) in row3 {
            profiles[k] = KeySwipeProfile(swipeUp: .text(up), swipeDown: down, longPress: .text(up))
        }

        // Comma key on Row 4
        profiles["comma"] = KeySwipeProfile(swipeUp: .text("。"), swipeDown: .text("、"), longPress: .text("。"))

        return KeyboardCustomConfig(
            keyProfiles: profiles,
            enableSwipeDown: false,
            showTopHints: true,
            showBottomHints: false,
            showKeyPopup: false,
            swipeThreshold: 24.0,
            longPressDuration: 0.30,
            heightPreset: .standard,
            colorScheme: .autoGlass,
            candidateFontSize: 19.0,
            composingFontSize: 12.0,
            candidateBarHeight: 52.0,
            glassDarkness: 0.22,
            handwritingHighAccuracy: true,
            handwritingAutoDelay: 0.42,
            backspaceSwipeMode: .slideFastDelete,
            customPhrases: [],
            customBigrams: [
                CustomBigramEntry(trigger: "吗", nextText: "？"),
                CustomBigramEntry(trigger: "今天", nextText: "天气"),
                CustomBigramEntry(trigger: "thank", nextText: "you")
            ]
        )
    }
}

/// Manages persistence, live reload, and JSON import/export of Hamster-style custom config.
public final class CustomConfigStore {
    public static let shared = CustomConfigStore()
    public static let didChangeNotification = Notification.Name("com.custom.SogouStyleKB.customConfigChanged")

    private let lock = NSLock()
    private var cachedConfig: KeyboardCustomConfig

    private var configURL: URL {
        KeyboardSettings.shared.storageContainerURL.appendingPathComponent("custom_config_v1.json")
    }

    private init() {
        self.cachedConfig = KeyboardCustomConfig.defaultSogouProfile()
        reloadFromDisk()
    }

    public var config: KeyboardCustomConfig {
        lock.lock()
        defer { lock.unlock() }
        return cachedConfig
    }

    public func reloadFromDisk() {
        guard let data = try? Data(contentsOf: configURL),
              var decoded = try? JSONDecoder().decode(KeyboardCustomConfig.self, from: data) else {
            return
        }
        // Clean up legacy demo placeholder phrases & overly tight v1.0 swipe threshold on upgrade
        let legacyDemos: Set<String> = ["example@icloud.com", "好的，没问题！", "On my way!", "Thank you so much!"]
        let beforeCount = decoded.customPhrases.count
        decoded.customPhrases.removeAll { legacyDemos.contains($0.text) }
        var migrated = (decoded.customPhrases.count != beforeCount)
        if decoded.swipeThreshold <= 14.0 {
            decoded.swipeThreshold = 24.0
            decoded.enableSwipeDown = false
            migrated = true
        }
        if decoded.candidateBarHeight < 50.0 {
            decoded.candidateBarHeight = 52.0
            migrated = true
        }
        lock.lock()
        cachedConfig = decoded
        lock.unlock()
        if migrated {
            save(decoded)
        }
    }

    public func update(_ transform: (inout KeyboardCustomConfig) -> Void) {
        lock.lock()
        var copy = cachedConfig
        transform(&copy)
        cachedConfig = copy
        lock.unlock()
        save(copy)
    }

    public func resetToDefault() {
        let def = KeyboardCustomConfig.defaultSogouProfile()
        lock.lock()
        cachedConfig = def
        lock.unlock()
        save(def)
    }

    public func exportJSONString() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func importJSONString(_ jsonString: String) -> Bool {
        guard let data = jsonString.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(KeyboardCustomConfig.self, from: data) else {
            return false
        }
        lock.lock()
        cachedConfig = decoded
        lock.unlock()
        save(decoded)
        return true
    }

    public func profile(forKey key: String) -> KeySwipeProfile? {
        config.keyProfiles[key.lowercased()]
    }

    public func matchingCustomPhrases(forCode code: String) -> [CustomPhraseEntry] {
        let lower = code.lowercased()
        guard !lower.isEmpty else { return [] }
        let entries = config.customPhrases
        let exact = entries.filter { $0.code.lowercased() == lower }
        let prefix = entries.filter {
            let c = $0.code.lowercased()
            return c != lower && c.hasPrefix(lower)
        }
        return exact + prefix
    }

    public func matchingCustomBigrams(forTrigger trigger: String, isEnglish: Bool) -> [String] {
        let key = isEnglish ? trigger.lowercased() : trigger
        return config.customBigrams
            .filter { (isEnglish ? $0.trigger.lowercased() : $0.trigger) == key }
            .map { $0.nextText }
    }

    private func save(_ cfg: KeyboardCustomConfig) {
        if let data = try? JSONEncoder().encode(cfg) {
            try? data.write(to: configURL, options: .atomic)
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
