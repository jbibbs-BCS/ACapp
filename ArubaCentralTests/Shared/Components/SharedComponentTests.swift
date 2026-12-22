import XCTest
import SwiftUI
@testable import ArubaCentral

final class SharedComponentTests: XCTestCase {

    // MARK: - Color+Brand: health token round-trips (unchanged API)

    func testHealthColorGood() {
        XCTAssertEqual(Color.healthColor(for: .good), Color.healthGood)
    }

    func testHealthColorWarning() {
        XCTAssertEqual(Color.healthColor(for: .warning), Color.healthWarning)
    }

    func testHealthColorCritical() {
        XCTAssertEqual(Color.healthColor(for: .critical), Color.healthCritical)
    }

    // MARK: - Contrast

    /// Every color used for text must reach 4.5:1 on each surface it appears on.
    func testTextColorsAreReadableInBothAppearances() {
        let text: [(String, Color)] = [
            ("brandAccent", .brandAccent), ("healthGood", .healthGood), ("healthWarning", .healthWarning),
            ("healthCritical", .healthCritical), ("statusMinor", .statusMinor), ("statusNeutral", .statusNeutral),
        ]
        for style in [UIUserInterfaceStyle.light, .dark] {
            for (name, color) in text {
                XCTAssertGreaterThanOrEqual(contrast(color, .cardBackground, style), 4.5, "\(name) on card")
                XCTAssertGreaterThanOrEqual(contrast(color, .appBackground, style), 4.5, "\(name) on background")
                XCTAssertGreaterThanOrEqual(contrast(.onAccent, color, style), 4.5, "onAccent on \(name)")
            }
        }
    }

    func testStatusColorsAreDistinctFromTheBrand() {
        XCTAssertNotEqual(Color.healthCritical, Color.brandAccent)
        XCTAssertNotEqual(Color.healthWarning, Color.brandAccent)
        XCTAssertNotEqual(Color.healthGood, Color.brandAccent)
    }

    private func contrast(_ a: Color, _ b: Color, _ style: UIUserInterfaceStyle) -> Double {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let levels = [a, b].map { luminance(UIColor($0).resolvedColor(with: traits)) }.sorted()
        return (levels[1] + 0.05) / (levels[0] + 0.05)
    }

    private func luminance(_ color: UIColor) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let linear = [red, green, blue].map { value -> Double in
            let v = Double(value)
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    // MARK: - Brand

    func testBrandImagesExist() {
        XCTAssertNotNil(UIImage(named: Brand.current.logoAsset))
        XCTAssertNotNil(UIImage(named: Brand.current.markAsset))
    }

    // MARK: - Device status

    func testUnknownStatusIsNotShownAsDown() {
        XCTAssertEqual(DeviceStatus.unknown.label, "Unknown")
        XCTAssertEqual(DeviceStatus.unknown.longLabel, "Unknown")
        XCTAssertNotEqual(DeviceStatus.unknown.color, DeviceStatus.down.color)
        XCTAssertNotEqual(DeviceStatus.unknown.systemImage, DeviceStatus.down.systemImage)
    }

    // MARK: - Uptime

    func testUptimeShowsTheTwoLargestUnits() {
        XCTAssertEqual(UptimeText.short(84 * 86_400 + 3 * 3_600 + 60), "84d 3h")
        XCTAssertEqual(UptimeText.short(3 * 3_600 + 12 * 60), "3h 12m")
        XCTAssertEqual(UptimeText.short(59), "0m")
    }

    // MARK: - HealthLevel accessibility labels

    func testHealthLevelAccessibilityLabelGood() {
        XCTAssertEqual(HealthLevel.good.accessibilityLabel, "Good")
    }

    func testHealthLevelAccessibilityLabelWarning() {
        XCTAssertEqual(HealthLevel.warning.accessibilityLabel, "Warning")
    }

    func testHealthLevelAccessibilityLabelCritical() {
        XCTAssertEqual(HealthLevel.critical.accessibilityLabel, "Critical")
    }

    // MARK: - LoadState helpers

    func testLoadStateViewInitWithLoaded() {
        let state: LoadState<String> = .loaded("hello")
        let _ = LoadStateView(state: state, content: { Text($0) }, retry: {})
    }

    func testLoadStateViewInitWithError() {
        let state: LoadState<String> = .error(.networkError)
        let _ = LoadStateView(state: state, content: { Text($0) }, retry: {})
    }

    // MARK: - HealthBadgePillView

    func testHealthBadgePillCompactInits() {
        let _ = HealthBadgePillView(size: .compact, level: .good)
        let _ = HealthBadgePillView(size: .compact, level: .warning)
        let _ = HealthBadgePillView(size: .compact, level: .critical)
    }

    func testHealthBadgePillStandardInits() {
        let _ = HealthBadgePillView(size: .standard, level: .good)
    }

    // MARK: - AlertSeverityBadgeView

    func testAlertSeverityBadgeInits() {
        let _ = AlertSeverityBadgeView(severity: .critical)
        let _ = AlertSeverityBadgeView(severity: .major)
        let _ = AlertSeverityBadgeView(severity: .minor)
        let _ = AlertSeverityBadgeView(severity: .info)
    }

    // MARK: - DeviceStatusBadge

    func testDeviceStatusBadgeUpInits() {
        let _ = DeviceStatusBadge(status: .up)
    }

    func testDeviceStatusBadgeDownInits() {
        let _ = DeviceStatusBadge(status: .down)
    }

    // MARK: - BrandedTabPicker

    func testBrandedTabPickerInits() {
        let _ = BrandedTabPicker(tabs: ["Overview", "Radios", "Clients"], selection: .constant(0))
    }

    func testBrandedTabPickerSingleTab() {
        let _ = BrandedTabPicker(tabs: ["Overview"], selection: .constant(0))
    }

    // MARK: - SiteHealthHeaderView

    func testSiteHealthHeaderViewInits() {
        let site = Site(id: "s1", name: "HQ", healthPct: 90, deviceCount: 10, clientCount: 50)
        let _ = SiteHealthHeaderView(site: site)
    }
}
