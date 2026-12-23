import CryptoKit
import Foundation

/// The last good answer to a few questions, for when Central can't be reached. Only network
/// equipment, sites and alerts are kept here, never client devices. The files are encrypted while
/// the phone is locked and stay out of backups.
final class OfflineStore {
    static let shared = OfflineStore(directory: URL.applicationSupportDirectory.appending(path: "OfflineCopy"))

    struct Copy {
        let data: Data
        let date: Date
    }

    private let directory: URL
    private let now: () -> Date
    private static let maxAge: TimeInterval = 7 * 86_400

    init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.directory = directory
        self.now = now
    }

    func save(_ data: Data, for url: URL) {
        let manager = FileManager.default
        do {
            if !manager.fileExists(atPath: directory.path) {
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                var folder = directory
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try folder.setResourceValues(values)
            }
            let file = location(of: url)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            try manager.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
        } catch {
            // Without a copy the app simply shows its usual error when offline.
        }
    }

    func copy(for url: URL) -> Copy? {
        let file = location(of: url)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let date = attributes[.modificationDate] as? Date, now().timeIntervalSince(date) < Self.maxAge,
              let data = try? Data(contentsOf: file) else { return nil }
        return Copy(data: data, date: date)
    }

    func removeAll() { try? FileManager.default.removeItem(at: directory) }

    private func location(of url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name)
    }
}
