import SwiftUI
import UIKit

private extension UIColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    /// A color with its own light and dark values.
    nonisolated init(light: UInt32, dark: UInt32) {
        let lightColor = UIColor(hex: light)
        let darkColor = UIColor(hex: dark)
        // SwiftUI may resolve colors off the main thread, so this closure can't be main-actor bound.
        self.init(uiColor: UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }
}

// Text colors below meet 4.5:1 on cards, on the app background and on their own 12% tint,
// in both appearances. Check that again before changing a value.

// MARK: - Surfaces

extension Color {
    static let appBackground  = Color(light: 0xF2F4F8, dark: 0x080F1E)
    static let cardBackground = Color(light: 0xFFFFFF, dark: 0x131D30)
    static let cardBorder     = Color(light: 0xDFE4EC, dark: 0x26334B)
}

// MARK: - Brand

extension Color {
    static let brandAccent = Color(light: Brand.current.accentLight, dark: Brand.current.accentDark)
    /// Text and icons on a solid accent or status color.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x08142B)
}

// MARK: - Status

extension Color {
    static let healthGood     = Color(light: 0x1A7547, dark: 0x6CD69B)
    static let healthWarning  = Color(light: 0x8A5200, dark: 0xF3BE62)
    static let healthCritical = Color(light: 0xB9261B, dark: 0xFF9084)
    static let statusMinor    = Color(light: 0x5B4BB7, dark: 0xB9AEFF)
    /// Unknown, inactive or merely informational.
    static let statusNeutral  = Color(light: 0x53607A, dark: 0xA6B3C9)

    static func healthColor(for level: HealthLevel) -> Color {
        switch level {
        case .good:     return .healthGood
        case .warning:  return .healthWarning
        case .critical: return .healthCritical
        }
    }
}

// MARK: - Status display

extension HealthLevel {
    var accessibilityLabel: String {
        switch self {
        case .good:     return "Good"
        case .warning:  return "Warning"
        case .critical: return "Critical"
        }
    }

    var systemImage: String {
        switch self {
        case .good:     return "checkmark.circle.fill"
        case .warning:  return "exclamationmark.triangle.fill"
        case .critical: return "xmark.circle.fill"
        }
    }
}

extension DeviceStatus {
    var color: Color {
        switch self {
        case .up:      return .healthGood
        case .down:    return .healthCritical
        case .unknown: return .statusNeutral
        }
    }

    /// Short form for badges.
    var label: String {
        switch self {
        case .up:      return "Up"
        case .down:    return "Down"
        case .unknown: return "Unknown"
        }
    }

    /// Longer form for detail rows and VoiceOver.
    var longLabel: String {
        switch self {
        case .up:      return "Online"
        case .down:    return "Offline"
        case .unknown: return "Unknown"
        }
    }

    var systemImage: String {
        switch self {
        case .up:      return "checkmark"
        case .down:    return "xmark"
        case .unknown: return "questionmark"
        }
    }
}
