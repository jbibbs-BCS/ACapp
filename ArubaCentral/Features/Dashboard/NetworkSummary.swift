import Foundation

/// What the Overview says about the network, worked out from Central's data.
struct NetworkSummary: Equatable {
    struct Entry: Identifiable, Equatable {
        let site: Site
        /// Devices offline, or nil while the device lists are still loading.
        let down: Int?

        var id: String { site.id }
    }

    /// Worst first.
    let needsAttention: [Entry]
    let healthy: [Entry]
    let down: Int?
    /// Nil until counted, or if that failed.
    let criticalAlerts: Int?
    let clients: Int

    /// `downBySite` is keyed by site name. Nil means the device lists haven't loaded.
    init(sites: [Site], downBySite: [String: Int]?, criticalAlerts: Int? = nil) {
        let entries = sites.map { site in
            Entry(site: site, down: downBySite.map { $0[site.name] ?? 0 })
        }
        needsAttention = entries
            .filter { $0.site.healthLevel != .good }
            .sorted {
                $0.site.healthPct != $1.site.healthPct
                    ? $0.site.healthPct < $1.site.healthPct
                    : $0.site.name.localizedStandardCompare($1.site.name) == .orderedAscending
            }
        healthy = entries
            .filter { $0.site.healthLevel == .good }
            .sorted { $0.site.name.localizedStandardCompare($1.site.name) == .orderedAscending }
        down = downBySite == nil ? nil : entries.reduce(0) { $0 + ($1.down ?? 0) }
        self.criticalAlerts = criticalAlerts
        clients = sites.reduce(0) { $0 + $1.clientCount }
    }

    var entries: [Entry] { needsAttention + healthy }

    var headline: String {
        let total = entries.count
        if needsAttention.isEmpty { return total == 1 ? "Your site is healthy" : "All \(total) sites are healthy" }
        return "\(needsAttention.count) of \(total) sites need\(needsAttention.count == 1 ? "s" : "") attention"
    }

    var detail: String {
        guard let worst = needsAttention.first else {
            guard let down else { return "Checking devices\u{2026}" }
            return down == 0 ? "Every device is up." : "\(Self.devices(down)) down, but no site is badly affected."
        }
        let lowest = "\(worst.site.name) has the lowest health, at \(worst.site.healthPct)%."
        guard let down, let here = worst.down, here > 0 else { return lowest }
        if here == down {
            return "\(worst.site.name) is worst, with \(down == 1 ? "the only device" : "all \(down) of the devices") that\(down == 1 ? "\u{2019}s" : " are") down."
        }
        return "\(worst.site.name) is worst, with \(here) of the \(down) devices that are down."
    }

    static func devices(_ count: Int) -> String {
        count == 1 ? "1 device is" : "\(count) devices are"
    }
}

extension NetworkSummary.Entry {
    /// "4 devices down, 3 alerts"
    var detail: String {
        var parts: [String] = []
        if let down, down > 0 { parts.append("\(down) device\(down == 1 ? "" : "s") down") }
        if site.alertCount > 0 { parts.append("\(site.alertCount) alert\(site.alertCount == 1 ? "" : "s")") }
        if parts.isEmpty { return down == nil ? "\(site.deviceCount) devices" : "All devices up" }
        return parts.joined(separator: ", ")
    }
}
