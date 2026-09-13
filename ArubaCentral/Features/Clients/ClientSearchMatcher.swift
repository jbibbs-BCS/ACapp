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
        normalizedMAC(value).count == 12
    }

    nonisolated static func rankedMatches(
        for query: String,
        in clients: [CentralClient],
        limit: Int = 50
    ) -> [CentralClient] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, limit > 0 else { return [] }

        let macQuery = normalizedMAC(trimmedQuery)
        let isMACTerm = trimmedQuery.unicodeScalars.allSatisfy {
            isHexadecimal($0) || ".:- ".unicodeScalars.contains($0)
        } && !isIPv4Address(trimmedQuery)
        let textQuery = folded(trimmedQuery)

        let sortedCandidates = clients.compactMap { client -> (client: CentralClient, rank: Int, mac: String, name: String)? in
            let mac = normalizedMAC(client.macAddress)
            let name = client.name ?? ""
            let ipAddress = client.ipAddress ?? ""
            let rank: Int?

            if isMACTerm, !macQuery.isEmpty {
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

    private nonisolated static func isHexadecimal(_ scalar: UnicodeScalar) -> Bool {
        (48...57).contains(scalar.value) ||
        (65...70).contains(scalar.value) ||
        (97...102).contains(scalar.value)
    }

    private nonisolated static func isIPv4Address(_ value: String) -> Bool {
        let octets = value.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { octet in
            !octet.isEmpty && octet.allSatisfy(\.isWholeNumber) && (Int(octet) ?? 256) <= 255
        }
    }
}
