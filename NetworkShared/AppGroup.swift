import Foundation

/// What the app and its widget share.
enum AppGroup {
    static let id = "group.Bibbs.ArubaCentral"

    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }
}
