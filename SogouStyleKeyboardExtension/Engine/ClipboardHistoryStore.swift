import Foundation
import UIKit

/// Local clipboard history manager storing up to 20 most recent items (FIFO eviction beyond 20).
public final class ClipboardHistoryStore {
    public static let shared = ClipboardHistoryStore()
    public static let maxItems = 20

    public struct Entry: Codable, Equatable {
        public let text: String
        public let timestamp: TimeInterval
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var lastObservedChangeCount: Int = -1

    private var storageURL: URL {
        KeyboardSettings.shared.storageContainerURL.appendingPathComponent("clipboard_history_v1.json")
    }

    private init() {
        loadFromDisk()
    }

    public var items: [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    /// Reads the system pasteboard (when Full Access is granted) and appends any new text.
    /// Automatically trims history to the latest 20 entries, evicting the oldest items.
    @discardableResult
    public func captureSystemPasteboardIfNeeded(hasFullAccess: Bool) -> Bool {
        guard hasFullAccess else { return false }
        let pb = UIPasteboard.general
        let currentCount = pb.changeCount
        guard currentCount != lastObservedChangeCount else { return false }
        lastObservedChangeCount = currentCount

        guard let text = pb.string?.trimmingCharacters(in: .newlines), !text.isEmpty else {
            return false
        }
        return addItem(text)
    }

    @discardableResult
    public func addItem(_ rawText: String) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        lock.lock()
        entries.removeAll { $0.text == rawText }
        entries.insert(Entry(text: rawText, timestamp: Date().timeIntervalSince1970), at: 0)
        if entries.count > Self.maxItems {
            entries = Array(entries.prefix(Self.maxItems))
        }
        let copy = entries
        lock.unlock()

        saveToDisk(copy)
        return true
    }

    public func deleteItem(at index: Int) {
        lock.lock()
        guard index >= 0 && index < entries.count else {
            lock.unlock()
            return
        }
        entries.remove(at: index)
        let copy = entries
        lock.unlock()
        saveToDisk(copy)
    }

    public func clearAll() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
        saveToDisk([])
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([Entry].self, from: data) else {
            return
        }
        lock.lock()
        entries = Array(decoded.prefix(Self.maxItems))
        lock.unlock()
    }

    private func saveToDisk(_ list: [Entry]) {
        DispatchQueue.global(qos: .utility).async { [url = storageURL] in
            if let data = try? JSONEncoder().encode(list) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
