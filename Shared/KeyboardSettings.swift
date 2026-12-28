import Foundation

public enum PinyinInputScheme: String, CaseIterable, Codable {
    case fullPinyin = "full"
    case xiaohe = "xiaohe"
    case ziranma = "ziranma"
    case sogou = "sogou"
    case microsoft = "microsoft"

    public var displayName: String {
        switch self {
        case .fullPinyin: return "全拼"
        case .xiaohe: return "小鹤双拼"
        case .ziranma: return "自然码"
        case .sogou: return "搜狗双拼"
        case .microsoft: return "微软双拼"
        }
    }

    public var shortName: String {
        switch self {
        case .fullPinyin: return "全拼"
        case .xiaohe: return "小鹤"
        case .ziranma: return "自然码"
        case .sogou: return "搜狗"
        case .microsoft: return "微软"
        }
    }

    public var isShuangpin: Bool {
        self != .fullPinyin
    }
}

public final class KeyboardSettings {
    public static let shared = KeyboardSettings()
    public static let appGroupIdentifier = "group.com.custom.SogouStyleKB"

    private let defaults: UserDefaults

    private enum Keys {
        static let pinyinScheme = "kb.pinyinScheme"
        static let fuzzyPinyin = "kb.fuzzyPinyin"
        static let hapticFeedback = "kb.hapticFeedback.v2"
        static let smartPrediction = "kb.smartPrediction"
        static let englishAutoSpace = "kb.englishAutoSpace"
        static let fullWidthSymbols = "kb.fullWidthSymbols"
    }

    private init() {
        // Gracefully use App Group when provisioned; fall back to local container
        // so free Apple ID / sideloaded builds never fail or crash.
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier) != nil,
           let groupDefaults = UserDefaults(suiteName: Self.appGroupIdentifier) {
            self.defaults = groupDefaults
        } else {
            self.defaults = UserDefaults.standard
        }
    }

    public var storageContainerURL: URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier) {
            return groupURL
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        return appSupport
    }

    public var pinyinScheme: PinyinInputScheme {
        get {
            guard let raw = defaults.string(forKey: Keys.pinyinScheme),
                  let scheme = PinyinInputScheme(rawValue: raw) else {
                return .fullPinyin
            }
            return scheme
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.pinyinScheme)
        }
    }

    public var fuzzyPinyinEnabled: Bool {
        get { defaults.object(forKey: Keys.fuzzyPinyin) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.fuzzyPinyin) }
    }

    public var hapticFeedbackEnabled: Bool {
        get { defaults.object(forKey: Keys.hapticFeedback) as? Bool ?? false }
        set { defaults.set(newValue, forKey: Keys.hapticFeedback) }
    }

    public var smartPredictionEnabled: Bool {
        get { defaults.object(forKey: Keys.smartPrediction) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.smartPrediction) }
    }

    public var englishAutoSpaceEnabled: Bool {
        get { defaults.object(forKey: Keys.englishAutoSpace) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.englishAutoSpace) }
    }

    public var fullWidthSymbols: Bool {
        get { defaults.object(forKey: Keys.fullWidthSymbols) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.fullWidthSymbols) }
    }

    public func cyclePinyinScheme() -> PinyinInputScheme {
        let all = PinyinInputScheme.allCases
        let currentIndex = all.firstIndex(of: pinyinScheme) ?? 0
        let next = all[(currentIndex + 1) % all.count]
        pinyinScheme = next
        return next
    }
}
