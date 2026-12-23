import Foundation

/// The network at a glance, as the widget shows it.
struct StatusSnapshot: Codable, Equatable {
    /// One kind of device. A device in an unknown state is in the total only.
    struct Tally: Codable, Equatable {
        var up = 0
        var down = 0
        var total = 0

        mutating func add(isUp: Bool, isDown: Bool) {
            if isUp { up += 1 }
            if isDown { down += 1 }
            total += 1
        }

        static func + (one: Tally, other: Tally) -> Tally {
            Tally(up: one.up + other.up, down: one.down + other.down, total: one.total + other.total)
        }
    }

    struct SiteLine: Codable, Equatable, Identifiable {
        let name: String
        let healthPct: Int
        let accessPoints: Tally
        let switches: Tally

        var id: String { name }
        var down: Int { accessPoints.down + switches.down }

        /// "2 APs, 1 switch down"
        var downText: String? {
            var parts: [String] = []
            if accessPoints.down > 0 { parts.append("\(accessPoints.down) AP\(accessPoints.down == 1 ? "" : "s")") }
            if switches.down > 0 { parts.append("\(switches.down) switch\(switches.down == 1 ? "" : "es")") }
            return parts.isEmpty ? nil : parts.joined(separator: ", ") + " down"
        }
    }

    let date: Date
    let siteCount: Int
    let clients: Int
    let accessPoints: Tally
    let switches: Tally
    let critical: Int
    /// Sites in poor health or with a device down, worst first. Only the first few are kept.
    let worst: [SiteLine]
    let needAttention: Int

    var down: Int { accessPoints.down + switches.down }

    init(date: Date, sites: [SiteLine], clients: Int, critical: Int) {
        // As in the app: 80 and up is healthy.
        let troubled = sites.filter { $0.healthPct < 80 || $0.down > 0 }.sorted {
            $0.healthPct != $1.healthPct
                ? $0.healthPct < $1.healthPct
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        self.date = date
        siteCount = sites.count
        self.clients = clients
        accessPoints = sites.reduce(Tally()) { $0 + $1.accessPoints }
        switches = sites.reduce(Tally()) { $0 + $1.switches }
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
