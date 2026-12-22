import Foundation

enum ClientSearchMatcher {
    nonisolated static func normalizedMAC(_ value: String) -> String {
        value.unicodeScalars
            .filter(isHexadecimal)
            .map(String.init)
            .joined()
            .lowercased()
    }

    nonisolated static func isCompleteMAC(_ value: String) -> Bool {
        // Names can contain twelve hex letters by chance; only accept MAC-style text.
        isMACFormatted(value.trimmingCharacters(in: .whitespacesAndNewlines))
            && normalizedMAC(value).count == 12
    }

    /// The hex digits of a full or partial MAC search term, or nil when the text reads
    /// as a name, an IP address or a short plain number.
    nonisolated static func macSearchTerm(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isMACFormatted(trimmed),
              !isDottedNumericTerm(trimmed),
              !isBareDecimalShortTerm(trimmed) else { return nil }
        let mac = normalizedMAC(trimmed)
        return mac.isEmpty ? nil : mac
    }

    nonisolated static func rankedMatches(
        for query: String,
        in clients: [CentralClient],
        limit: Int = 50
    ) -> [CentralClient] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, limit > 0 else { return [] }

        let macQuery = macSearchTerm(trimmedQuery)
        let textQuery = folded(trimmedQuery)

        let sortedCandidates = clients.compactMap { client -> (client: CentralClient, rank: Int, mac: String, name: String)? in
            let mac = normalizedMAC(client.macAddress)
            let name = client.name ?? ""
            let ipAddress = client.ipAddress ?? ""
            let rank: Int?

            if let macQuery {
                if mac == macQuery {
                    rank = 0
                } else if mac.hasPrefix(macQuery) {
                    rank = 3
                } else if mac.contains(macQuery) {
                    rank = 4
                } else {
                    rank = nil
                }
            } else {
                let foldedName = folded(name)
                let foldedIP = folded(ipAddress)

                if foldedIP == textQuery {
                    rank = 1
                } else if foldedName == textQuery {
                    rank = 2
                } else if foldedName.hasPrefix(textQuery) || foldedIP.hasPrefix(textQuery) {
                    rank = 3
                } else if foldedName.contains(textQuery) || foldedIP.contains(textQuery) {
                    rank = 4
                } else {
                    rank = nil
                }
            }

            guard let rank else { return nil }
            return (client, rank, mac, name)
        }
        .sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            let nameComparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameComparison != .orderedSame { return nameComparison == .orderedAscending }
            return lhs.mac < rhs.mac
        }

        var seenMACs = Set<String>()
        return sortedCandidates
            .filter { seenMACs.insert($0.mac).inserted }
            .prefix(limit)
            .map { $0.client }
    }

    private nonisolated static func folded(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private nonisolated static func isMACFormatted(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy {
            isHexadecimal($0) || ".:- ".unicodeScalars.contains($0)
        }
    }

    private nonisolated static func isHexadecimal(_ scalar: UnicodeScalar) -> Bool {
        (48...57).contains(scalar.value) ||
        (65...70).contains(scalar.value) ||
        (97...102).contains(scalar.value)
    }

    private nonisolated static func isDottedNumericTerm(_ value: String) -> Bool {
        value.contains(".") && value.unicodeScalars.allSatisfy {
            (48...57).contains($0.value) || $0 == "."
        }
    }

    private nonisolated static func isBareDecimalShortTerm(_ value: String) -> Bool {
        value.count < 12 && value.unicodeScalars.allSatisfy {
            (48...57).contains($0.value)
        }
    }
}
