import Foundation

/// The network held in memory for searching. Text is prepared once here, so filtering thousands of
/// clients on each keystroke stays quick.
struct SearchIndex {
    enum Group: Int, CaseIterable, Identifiable {
        case sites, accessPoints, switches, clients

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .sites:        return "Sites"
            case .accessPoints: return "Access Points"
            case .switches:     return "Switches"
            case .clients:      return "Clients"
            }
        }
    }

    struct Matches: Identifiable {
        let group: Group
        let results: [SearchResult]
        /// All matches, including those past the limit.
        let total: Int

        var id: Int { group.rawValue }
    }

    private struct Entry {
        let result: SearchResult
        let name: String
        let terms: [String]     // folded names, IPs and serials
        let macs: [String]      // hex digits only
    }

    private var entries: [Group: [Entry]] = [:]

    var isEmpty: Bool { entries.values.allSatisfy(\.isEmpty) }

    mutating func setSites(_ sites: [Site]) {
        entries[.sites] = sites.map { Self.entry(.site($0), terms: [$0.name], macs: []) }
    }

    mutating func setAccessPoints(_ aps: [AccessPoint]) {
        entries[.accessPoints] = aps.map {
            Self.entry(.ap($0), terms: [$0.name, $0.ipAddress, $0.serial], macs: [$0.macAddress])
        }
    }

    /// A stack is one result, found by any of its members.
    mutating func setSwitches(_ switches: [CentralSwitch]) {
        entries[.switches] = switches.groupedIntoStacks().map { entry in
            let members: [CentralSwitch]
            let shown: CentralSwitch
            switch entry {
            case .standalone(let sw): members = [sw]; shown = sw
            case .stack(let stack):   members = stack.members; shown = stack.representative
            }
            return Self.entry(.switch_(shown), terms: members.flatMap { [$0.name, $0.ipAddress, $0.serial] },
                              macs: members.map(\.macAddress))
        }
    }

    mutating func setClients(_ clients: [CentralClient]) {
        entries[.clients] = clients.map {
            Self.entry(.client($0), terms: [$0.name, $0.ipAddress], macs: [$0.macAddress])
        }
    }

    func matches(for query: String, limit: Int = 50) -> [Matches] {
        let term = Self.folded(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !term.isEmpty else { return [] }
        // Fewer than four hex digits would match far too many addresses.
        let mac = ClientSearchMatcher.macSearchTerm(term).flatMap { $0.count >= 4 ? $0 : nil }

        return Group.allCases.compactMap { group in
            let ranked = (entries[group] ?? []).compactMap { entry -> (rank: Int, entry: Entry)? in
                let ranks = entry.terms.compactMap { Self.rank($0, term) }
                    + (mac.map { mac in entry.macs.compactMap { Self.rank($0, mac) } } ?? [])
                return ranks.min().map { ($0, entry) }
            }
            .sorted {
                $0.rank != $1.rank
                    ? $0.rank < $1.rank
                    : $0.entry.name.localizedStandardCompare($1.entry.name) == .orderedAscending
            }
            guard !ranked.isEmpty else { return nil }
            return Matches(group: group, results: ranked.prefix(limit).map { $0.entry.result }, total: ranked.count)
        }
    }

    /// 0 for an exact match, 1 for a prefix, 2 for a match elsewhere.
    private static func rank(_ text: String, _ term: String) -> Int? {
        if text == term { return 0 }
        if text.hasPrefix(term) { return 1 }
        return text.contains(term) ? 2 : nil
    }

    private static func entry(_ result: SearchResult, terms: [String?], macs: [String?]) -> Entry {
        Entry(result: result, name: result.displayName,
              terms: terms.compactMap { $0 }.filter { !$0.isEmpty }.map(folded),
              macs: macs.compactMap { $0 }.map(ClientSearchMatcher.normalizedMAC).filter { !$0.isEmpty })
    }

    private nonisolated static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
