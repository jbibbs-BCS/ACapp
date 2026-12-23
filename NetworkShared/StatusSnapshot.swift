import Foundation

/// The network at a glance, as the widget shows it.
struct StatusSnapshot: Codable, Equatable {
    struct SiteLine: Codable, Equatable, Identifiable {
        let name: String
        let healthPct: Int
        let down: Int

        var id: String { name }
    }

    let date: Date
    let siteCount: Int
    let clients: Int
    let down: Int
    let critical: Int
    /// Sites that aren't healthy, worst first. Only the first few are kept.
    let worst: [SiteLine]
    let needAttention: Int

    init(date: Date, sites: [SiteLine], clients: Int, critical: Int) {
        // As in the app: 80 and up is healthy.
        let troubled = sites.filter { $0.healthPct < 80 }.sorted {
            $0.healthPct != $1.healthPct
                ? $0.healthPct < $1.healthPct
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        self.date = date
        siteCount = sites.count
        self.clients = clients
        down = sites.reduce(0) { $0 + $1.down }
        self.critical = critical
        worst = Array(troubled.prefix(4))
        needAttention = troubled.count
    }

    /// Sites kept out of the app's own Overview, lowercased.
    static let hiddenSites: Set<String> = ["test equipment"]
}

/// The last snapshot, written by the app or the widget, whichever asked Central last.
enum StatusStore {
    private static let regionKey = "selectedRegionId"

    private static var file: URL? { AppGroup.folder?.appending(path: "status.json") }

    static func load() -> StatusSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(StatusSnapshot.self, from: data)
    }

    static func save(_ snapshot: StatusSnapshot) {
        guard let file, let data = try? JSONEncoder().encode(snapshot) else { return }
        // Readable while locked, because widgets are drawn then. It holds site names and counts only.
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() {
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    static var region: CentralRegion {
        let id = AppGroup.defaults?.string(forKey: regionKey)
        return CentralRegion.all.first { $0.id == id } ?? .defaultRegion
    }

    static func setRegion(_ region: CentralRegion) { AppGroup.defaults?.set(region.id, forKey: regionKey) }
}
