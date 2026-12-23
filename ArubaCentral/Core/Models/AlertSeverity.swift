enum AlertSeverity: String, Codable, Comparable, Equatable {
    case critical = "Critical"
    case major = "Major"
    case minor = "Minor"
    case info = "Info"

    /// Central's spelling varies between APIs, so case is ignored.
    nonisolated init?(central text: String) {
        switch text.lowercased() {
        case "critical": self = .critical
        case "major":    self = .major
        case "minor":    self = .minor
        case "info":     self = .info
        default:         return nil
        }
    }

    private var sortOrder: Int {
        switch self {
        case .critical: return 0
        case .major:    return 1
        case .minor:    return 2
        case .info:     return 3
        }
    }

    static func < (lhs: AlertSeverity, rhs: AlertSeverity) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }
}

import SwiftUI

extension AlertSeverity {
    var color: Color {
        switch self {
        case .critical: return .healthCritical
        case .major:    return .healthWarning
        case .minor:    return .statusMinor
        case .info:     return .statusNeutral
        }
    }

    var systemImage: String {
        switch self {
        case .critical: return "exclamationmark.octagon.fill"
        case .major:    return "exclamationmark.triangle.fill"
        case .minor:    return "exclamationmark.circle.fill"
        case .info:     return "info.circle.fill"
        }
    }

    /// Plain symbols for icon tiles, which supply their own shape.
    var rowImage: String {
        switch self {
        case .critical: return "xmark"
        case .major:    return "exclamationmark.triangle"
        case .minor:    return "exclamationmark"
        case .info:     return "info"
        }
    }

    static let byImportance: [AlertSeverity] = [.critical, .major, .minor, .info]
}
