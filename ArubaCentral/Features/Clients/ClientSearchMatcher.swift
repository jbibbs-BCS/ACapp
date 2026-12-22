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
