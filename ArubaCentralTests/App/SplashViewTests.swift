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

    func testTracesNeverCross() {
        for screen in [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 1024, height: 1366)] {
            let traces = CircuitTrace.all(in: screen, logo: logo)
            // Up and down traces all start on the center line; compare those leaving the same way.
            for direction in [CGFloat(-1), 1] {
                let group = traces
                    .filter { $0.points[1].x == $0.points[0].x && ($0.end.y - $0.points[0].y) * direction > 0 }
                    .sorted { $0.points[0].x < $1.points[0].x }
                XCTAssertEqual(group.count, 11)
                for (index, trace) in group.enumerated() {
                    for other in group.dropFirst(index + 1) {
                        XCTAssertFalse(cross(trace, other), "\(trace.end) crosses \(other.end) on \(screen)")
                    }
                }
            }
        }
    }

    private func cross(_ a: CircuitTrace, _ b: CircuitTrace) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        for (p, q) in zip(a.points, a.points.dropFirst()) {
            for (r, s) in zip(b.points, b.points.dropFirst())
            where side(p, q, r) * side(p, q, s) < 0 && side(r, s, p) * side(r, s, q) < 0 {
                return true
            }
        }
        return false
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
