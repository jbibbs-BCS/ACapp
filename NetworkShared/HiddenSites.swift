import Foundation

/// Sites that are in Central but aren't part of the working network. Nothing at them is shown.
enum HiddenSites {
    private static let names: Set<String> = ["test equipment"]

    static func contains(_ siteName: String?) -> Bool {
        guard let siteName else { return false }
        return names.contains(siteName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}
