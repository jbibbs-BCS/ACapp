import XCTest
import SwiftUI
@testable import ArubaCentral

@MainActor
final class SplashViewTests: XCTestCase {
    private let logo = CGSize(width: 220, height: 180)

    func testTracesStayOnScreenAndEndOutsideTheLogo() {
        let screens = [
            CGSize(width: 375, height: 667), CGSize(width: 440, height: 956), CGSize(width: 874, height: 402),
            CGSize(width: 1024, height: 1366), CGSize(width: 1366, height: 1024),
        ]
        for screen in screens {
            let bounds = CGRect(origin: .zero, size: screen)
            let logoFrame = CGRect(x: (screen.width - logo.width) / 2, y: (screen.height - logo.height) / 2,
                                   width: logo.width, height: logo.height)
            let traces = CircuitTrace.all(in: screen, logo: logo)
            XCTAssertEqual(traces.count, 36)
            for trace in traces {
                XCTAssertTrue(bounds.insetBy(dx: 6, dy: 6).contains(trace.end), "\(trace.end) on \(screen)")
                XCTAssertTrue(logoFrame.contains(trace.points[0]), "Traces start hidden behind the logo")
                XCTAssertFalse(logoFrame.contains(trace.end), "\(trace.end) is hidden on \(screen)")
            }
        }
    }

    func testTracesAreTheSameEveryLaunch() {
        let screen = CGSize(width: 393, height: 852)
        XCTAssertEqual(CircuitTrace.all(in: screen, logo: logo), CircuitTrace.all(in: screen, logo: logo))
    }

    func testTracesSurviveAScreenSmallerThanTheLogo() {
        XCTAssertEqual(CircuitTrace.all(in: CGSize(width: 100, height: 100), logo: logo).count, 36)
    }

    func testLaunchImageExists() {
        XCTAssertNotNil(UIImage(named: "LaunchLogo"))
    }
}
