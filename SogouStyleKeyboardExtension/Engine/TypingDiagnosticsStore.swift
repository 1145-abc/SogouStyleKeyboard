import Foundation
import Security
import UIKit

public enum DiagnosticsPrivacyMode: String, Codable {
    /// Touch heatmap + key confusions + mistyped/non-top1 word samples (never full chat sentences).
    case corrections
    /// Touch heatmap + key confusions + numeric code lengths/ranks only (zero Chinese characters).
    case pureCoords

    public var displayName: String {
        switch self {
        case .corrections: return "纠错样本"
        case .pureCoords: return "纯坐标零汉字"
        }
    }
}

/// Privacy-first local typing diagnostics & automatic GitHub Private Repo uploader.
/// - Strictly skips password / OTP / credit card fields (`isPausedForSecureField`).
/// - Never logs full chat sentences; only per-key touch offset statistics, key confusions,
///   and mistyped / non-top1 candidate samples.
/// - Stores the user's Fine-grained GitHub PAT exclusively in the local iOS Keychain (never in source/IPA).
public final class TypingDiagnosticsStore {
    public static let shared = TypingDiagnosticsStore()

    public static let defaultRepo = "1145-abc/SogouStyleKB-Logs"
    public static let appVersion = "1.4.10"

    public struct KeyTouchStat: Codable {
        public var count: Int = 0
        public var sumDx: Double = 0
        public var sumDy: Double = 0
        public var sumDx2: Double = 0
        public var sumDy2: Double = 0
        public var edgeHits: Int = 0
        public var slideCorrected: Int = 0
        public var cancelledRecovered: Int = 0
        public var rolloverCount: Int = 0
    }

    public struct TypoSample: Codable {
        public let mistyped: String
        public let finalWord: String?
        public let finalPinyin: String?
        public let mode: String
        public let ts: Int
    }

    public struct RerankSample: Codable {
        public let code: String?
        public let codeLen: Int
        public let top1: String?
        public let picked: String?
        public let rank: Int
        public let mode: String
        public let ts: Int
    }

    private struct LocalBatch: Codable {
        var keyStats: [String: KeyTouchStat] = [:]
        var typoSamples: [TypoSample] = []
        var rerankSamples: [RerankSample] = []
        var pendingEvents: Int = 0
        var keyboardWidth: Int = 0
        var keyboardHeight: Int = 0
        var screenWidth: Int = 0
        var screenHeight: Int = 0
    }

    private struct KeyTouchSummary: Codable {
        let count: Int
        let meanDx: Double
        let meanDy: Double
        let stdDx: Double
        let stdDy: Double
        let sumDx: Double
        let sumDy: Double
        let sumDx2: Double
        let sumDy2: Double
        let edgeHits: Int
        let slideCorrected: Int
        let cancelledRecovered: Int
        let rolloverCount: Int
    }

    private struct UploadPayload: Codable {
        let schemaVersion: Int
        let appVersion: String
        let uploadedAt: String
        let privacyMode: String
        let pinyinScheme: String
        let fuzzyPinyin: Bool
        let screenWidth: Int
        let screenHeight: Int
        let keyboardWidth: Int
        let keyboardHeight: Int
        let totalTouchEvents: Int
        let keyStats: [String: KeyTouchSummary]
        let keyConfusions: [String: [String: Int]]
        let typoSamples: [TypoSample]
        let rerankSamples: [RerankSample]
    }

    private enum PrefKeys {
        static let autoUploadEnabled = "kb.diag.autoUploadEnabled"
        static let privacyMode = "kb.diag.privacyMode"
        static let lastUploadTime = "kb.diag.lastUploadTime"
        static let lastUploadStatus = "kb.diag.lastUploadStatus"
        static let targetRepo = "kb.diag.targetRepo"
    }

    private let keychainService = "com.custom.SogouStyleKB.diag"
    private let keychainAccount = "github_pat"

    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.custom.SogouStyleKB.diagIO", qos: .utility)
    private var batch = LocalBatch()
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var isUploading = false
    private var lastErrorTime: TimeInterval = 0

    /// Updated by KeyboardViewController on every field change; when true, ALL recording is suspended.
    public var isPausedForSecureField: Bool = false

    private var storageURL: URL {
        KeyboardSettings.shared.storageContainerURL.appendingPathComponent("typing_diagnostics_v1.json")
    }

    private init() {
        loadFromDisk()
    }

    // MARK: - Settings & Status

    public var isAutoUploadEnabled: Bool {
        get { defaults.object(forKey: PrefKeys.autoUploadEnabled) as? Bool ?? true }
        set { defaults.set(newValue, forKey: PrefKeys.autoUploadEnabled) }
    }

    public var privacyMode: DiagnosticsPrivacyMode {
        get {
            guard let raw = defaults.string(forKey: PrefKeys.privacyMode),
                  let mode = DiagnosticsPrivacyMode(rawValue: raw) else {
                return .corrections
            }
            return mode
        }
        set { defaults.set(newValue.rawValue, forKey: PrefKeys.privacyMode) }
    }

    public var targetRepo: String {
        get {
            let saved = defaults.string(forKey: PrefKeys.targetRepo)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (saved?.isEmpty == false) ? saved! : Self.defaultRepo
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed.isEmpty ? Self.defaultRepo : trimmed, forKey: PrefKeys.targetRepo)
        }
    }

    public var lastUploadTime: TimeInterval {
        defaults.double(forKey: PrefKeys.lastUploadTime)
    }

    public var lastUploadStatus: String {
        defaults.string(forKey: PrefKeys.lastUploadStatus) ?? "尚未上传"
    }

    public var pendingEventCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return batch.pendingEvents
    }

    public var hasBoundToken: Bool {
        readTokenFromKeychain() != nil
    }

    public var maskedToken: String {
        guard let token = readTokenFromKeychain(), token.count >= 12 else { return "未绑定" }
        let prefix = token.prefix(11)
        let suffix = token.suffix(4)
        return "\(prefix)••••\(suffix)"
    }

    public var compactBadgeTitle: String {
        if !isAutoUploadEnabled { return "日志·关" }
        if !hasBoundToken { return "日志·未绑" }
        return "日志·自动"
    }

    // MARK: - Keychain Token Management

    public func bindTokenFromPasteboard(hasFullAccess: Bool) -> (ok: Bool, message: String) {
        guard hasFullAccess else {
            return (false, "请先在系统设置开启「允许完全访问」")
        }
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return (false, "剪贴板为空，请先复制 GitHub Token")
        }
        // Accept classic ghp_ or fine-grained github_pat_ tokens
        let validPrefix = raw.hasPrefix("github_pat_") || raw.hasPrefix("ghp_")
        guard validPrefix && raw.count >= 24 && !raw.contains(" ") && !raw.contains("\n") else {
            return (false, "剪贴板不是有效 GitHub Token（应以 github_pat_ 或 ghp_ 开头）")
        }
        guard saveTokenToKeychain(raw) else {
            return (false, "本地 Keychain 保存失败")
        }
        isAutoUploadEnabled = true
        return (true, "Token 已安全绑定（\(maskedToken)）")
    }

    public func unbindToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
        defaults.set("已解绑", forKey: PrefKeys.lastUploadStatus)
    }

    private func saveTokenToKeychain(_ token: String) -> Bool {
        guard let data = token.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    private func readTokenFromKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Recording (Privacy-Guarded & Ultra-Fast)

    public func updateGeometry(keyboardSize: CGSize, screenSize: CGSize) {
        guard keyboardSize.width > 50, keyboardSize.height > 50 else { return }
        lock.lock()
        batch.keyboardWidth = Int(round(keyboardSize.width))
        batch.keyboardHeight = Int(round(keyboardSize.height))
        batch.screenWidth = Int(round(screenSize.width))
        batch.screenHeight = Int(round(screenSize.height))
        lock.unlock()
    }

    public func recordKeyTouch(
        keyId: String,
        dx: CGFloat,
        dy: CGFloat,
        wasOutsideFrame: Bool,
        wasSlideCorrected: Bool = false,
        wasCancelledRecovered: Bool = false,
        wasRollover: Bool = false
    ) {
        guard isAutoUploadEnabled, !isPausedForSecureField else { return }
        let ddx = Double(dx)
        let ddy = Double(dy)
        guard ddx.isFinite && ddy.isFinite && abs(ddx) < 120 && abs(ddy) < 120 else { return }

        lock.lock()
        var stat = batch.keyStats[keyId] ?? KeyTouchStat()
        stat.count += 1
        stat.sumDx += ddx
        stat.sumDy += ddy
        stat.sumDx2 += ddx * ddx
        stat.sumDy2 += ddy * ddy
        if wasOutsideFrame { stat.edgeHits += 1 }
        if wasSlideCorrected { stat.slideCorrected += 1 }
        if wasCancelledRecovered { stat.cancelledRecovered += 1 }
        if wasRollover { stat.rolloverCount += 1 }
        batch.keyStats[keyId] = stat
        batch.pendingEvents += 1
        lock.unlock()

        scheduleDebouncedSave()
    }

    public func recordTypoRepair(
        mistypedCode: String,
        intendedWord: String,
        intendedPinyin: String?,
        isEnglish: Bool
    ) {
        guard isAutoUploadEnabled, !isPausedForSecureField else { return }
        let cleanMistyped = mistypedCode.lowercased().replacingOccurrences(of: "'", with: "")
        guard cleanMistyped.count >= 2 && cleanMistyped.count <= 24 else { return }
        let pureCoords = (privacyMode == .pureCoords)
        let sample = TypoSample(
            mistyped: cleanMistyped,
            finalWord: pureCoords ? nil : intendedWord,
            finalPinyin: intendedPinyin,
            mode: isEnglish ? "en" : "zh",
            ts: Int(Date().timeIntervalSince1970)
        )

        lock.lock()
        batch.typoSamples.append(sample)
        if batch.typoSamples.count > 160 {
            batch.typoSamples.removeFirst(batch.typoSamples.count - 160)
        }
        batch.pendingEvents += 1
        lock.unlock()

        scheduleDebouncedSave()
    }

    public func recordRerankPick(
        code: String,
        top1: String,
        picked: String,
        rank: Int,
        isEnglish: Bool
    ) {
        guard isAutoUploadEnabled, !isPausedForSecureField else { return }
        guard rank >= 1 && rank <= 20 else { return }
        let cleanCode = code.lowercased().replacingOccurrences(of: "'", with: "")
        guard !cleanCode.isEmpty && cleanCode.count <= 24 else { return }
        let pureCoords = (privacyMode == .pureCoords)
        let sample = RerankSample(
            code: pureCoords ? nil : cleanCode,
            codeLen: cleanCode.count,
            top1: pureCoords ? nil : top1,
            picked: pureCoords ? nil : picked,
            rank: rank,
            mode: isEnglish ? "en" : "zh",
            ts: Int(Date().timeIntervalSince1970)
        )

        lock.lock()
        batch.rerankSamples.append(sample)
        if batch.rerankSamples.count > 160 {
            batch.rerankSamples.removeFirst(batch.rerankSamples.count - 160)
        }
        batch.pendingEvents += 1
        lock.unlock()

        scheduleDebouncedSave()
    }

    public func clearLocalLogs() {
        lock.lock()
        batch = LocalBatch()
        lock.unlock()
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            try? FileManager.default.removeItem(at: self.storageURL)
        }
    }

    // MARK: - Payload Export & GitHub Auto-Upload

    public func buildJSONString() -> String? {
        guard let data = buildPayloadData(snapshot: copyBatch()) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Background automatic upload triggered when keyboard dismisses or batch hits threshold.
    public func maybeAutoUpload(hasFullAccess: Bool) {
        guard hasFullAccess, isAutoUploadEnabled, hasBoundToken else { return }
        let now = Date().timeIntervalSince1970
        let pending = pendingEventCount
        guard pending > 0 else { return }

        let sinceLast = now - lastUploadTime
        let sinceErr = now - lastErrorTime
        if sinceErr < 900 { return } // 15-min backoff after transient network errors

        let shouldTrigger =
            (pending >= 200) ||
            (pending >= 80 && sinceLast >= 3600) ||
            (pending >= 15 && sinceLast >= 21600)
        guard shouldTrigger else { return }

        uploadNow(hasFullAccess: hasFullAccess, allowEmptyPing: false, completion: nil)
    }

    public func uploadNow(
        hasFullAccess: Bool,
        allowEmptyPing: Bool = false,
        completion: ((Bool, String) -> Void)?
    ) {
        guard hasFullAccess else {
            DispatchQueue.main.async { completion?(false, "需开启「允许完全访问」才能联网上传") }
            return
        }
        guard let token = readTokenFromKeychain() else {
            DispatchQueue.main.async { completion?(false, "尚未绑定 GitHub Token") }
            return
        }

        lock.lock()
        if isUploading {
            lock.unlock()
            DispatchQueue.main.async { completion?(false, "正在上传中…") }
            return
        }
        let snapshot = batch
        if snapshot.pendingEvents == 0 && !allowEmptyPing {
            lock.unlock()
            DispatchQueue.main.async { completion?(true, "暂无新增日志需要上传") }
            return
        }
        isUploading = true
        lock.unlock()

        ioQueue.async { [weak self] in
            guard let self = self else { return }
            guard let jsonData = self.buildPayloadData(snapshot: snapshot) else {
                self.finishUpload(success: false, statusText: "序列化失败", uploadedEvents: 0, completion: completion)
                return
            }

            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone.current
            df.dateFormat = "yyyy-MM-dd_HHmmss"
            let stamp = df.string(from: Date())
            let path = "logs/\(stamp).json"
            let repo = self.targetRepo
            guard let url = URL(string: "https://api.github.com/repos/\(repo)/contents/\(path)") else {
                self.finishUpload(success: false, statusText: "仓库路径无效", uploadedEvents: 0, completion: completion)
                return
            }

            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            req.httpMethod = "PUT"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("SogouStyleKB/\(Self.appVersion)", forHTTPHeaderField: "User-Agent")

            let bodyObj: [String: Any] = [
                "message": "diag: \(stamp) (\(snapshot.pendingEvents) events)",
                "content": jsonData.base64EncodedString()
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

            let session = URLSession(configuration: .ephemeral)
            let task = session.dataTask(with: req) { [weak self] _, response, error in
                defer { session.finishTasksAndInvalidate() }
                guard let self = self else { return }
                if let err = error {
                    self.lastErrorTime = Date().timeIntervalSince1970
                    let msg = "网络异常(\((err as NSError).code))"
                    self.finishUpload(success: false, statusText: msg, uploadedEvents: 0, completion: completion)
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200 || code == 201 {
                    let hm = DateFormatter()
                    hm.dateFormat = "HH:mm"
                    let timeStr = hm.string(from: Date())
                    let msg = "已上传 \(timeStr) (\(snapshot.pendingEvents)条)"
                    self.finishUpload(success: true, statusText: msg, uploadedEvents: snapshot.pendingEvents, completion: completion)
                } else {
                    self.lastErrorTime = Date().timeIntervalSince1970
                    let msg: String
                    switch code {
                    case 401: msg = "Token失效(401)"
                    case 403: msg = "Token权限不足(403)"
                    case 404: msg = "私有仓库不可见(404)"
                    default: msg = "上传失败(HTTP \(code))"
                    }
                    self.finishUpload(success: false, statusText: msg, uploadedEvents: 0, completion: completion)
                }
            }
            task.resume()
        }
    }

    private func finishUpload(
        success: Bool,
        statusText: String,
        uploadedEvents: Int,
        completion: ((Bool, String) -> Void)?
    ) {
        lock.lock()
        isUploading = false
        if success {
            // Reset uploaded delta counters while preserving geometry
            let kw = batch.keyboardWidth
            let kh = batch.keyboardHeight
            let sw = batch.screenWidth
            let sh = batch.screenHeight
            batch = LocalBatch()
            batch.keyboardWidth = kw
            batch.keyboardHeight = kh
            batch.screenWidth = sw
            batch.screenHeight = sh
        }
        lock.unlock()

        defaults.set(statusText, forKey: PrefKeys.lastUploadStatus)
        if success {
            defaults.set(Date().timeIntervalSince1970, forKey: PrefKeys.lastUploadTime)
            scheduleDebouncedSave()
        }

        if let completion = completion {
            DispatchQueue.main.async {
                completion(success, statusText)
            }
        }
    }

    private func copyBatch() -> LocalBatch {
        lock.lock()
        defer { lock.unlock() }
        return batch
    }

    private func buildPayloadData(snapshot: LocalBatch) -> Data? {
        var summaries: [String: KeyTouchSummary] = [:]
        var totalTouches = 0
        for (k, s) in snapshot.keyStats where s.count > 0 {
            totalTouches += s.count
            let n = Double(s.count)
            let meanDx = s.sumDx / n
            let meanDy = s.sumDy / n
            let varDx = max(0, (s.sumDx2 / n) - meanDx * meanDx)
            let varDy = max(0, (s.sumDy2 / n) - meanDy * meanDy)
            summaries[k] = KeyTouchSummary(
                count: s.count,
                meanDx: (meanDx * 100).rounded() / 100,
                meanDy: (meanDy * 100).rounded() / 100,
                stdDx: (sqrt(varDx) * 100).rounded() / 100,
                stdDy: (sqrt(varDy) * 100).rounded() / 100,
                sumDx: (s.sumDx * 100).rounded() / 100,
                sumDy: (s.sumDy * 100).rounded() / 100,
                sumDx2: (s.sumDx2 * 100).rounded() / 100,
                sumDy2: (s.sumDy2 * 100).rounded() / 100,
                edgeHits: s.edgeHits,
                slideCorrected: s.slideCorrected,
                cancelledRecovered: s.cancelledRecovered,
                rolloverCount: s.rolloverCount
            )
        }

        let iso = ISO8601DateFormatter().string(from: Date())
        let payload = UploadPayload(
            schemaVersion: 1,
            appVersion: Self.appVersion,
            uploadedAt: iso,
            privacyMode: privacyMode.rawValue,
            pinyinScheme: KeyboardSettings.shared.pinyinScheme.rawValue,
            fuzzyPinyin: KeyboardSettings.shared.fuzzyPinyinEnabled,
            screenWidth: snapshot.screenWidth,
            screenHeight: snapshot.screenHeight,
            keyboardWidth: snapshot.keyboardWidth,
            keyboardHeight: snapshot.keyboardHeight,
            totalTouchEvents: totalTouches,
            keyStats: summaries,
            keyConfusions: UserHabitStore.shared.exportKeyConfusions(),
            typoSamples: snapshot.typoSamples,
            rerankSamples: snapshot.rerankSamples
        )

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(payload)
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode(LocalBatch.self, from: data) else {
            return
        }
        lock.lock()
        batch = decoded
        lock.unlock()
    }

    private func scheduleDebouncedSave() {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            self.pendingSaveWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                let copy = self.copyBatch()
                if let data = try? JSONEncoder().encode(copy) {
                    try? data.write(to: self.storageURL, options: .atomic)
                }
            }
            self.pendingSaveWorkItem = item
            self.ioQueue.asyncAfter(deadline: .now() + 1.2, execute: item)
        }
    }
}
