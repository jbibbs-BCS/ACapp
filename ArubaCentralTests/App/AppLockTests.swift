import SwiftUI
import XCTest
@testable import ArubaCentral

@MainActor
final class AppLockTests: XCTestCase {
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    private var answer: Bool? = true
    private var askCount = 0

    func testLocksAtLaunchAndAfterAMinuteAwayOnly() async {
        let lock = makeLock(enabled: true)
        answer = false
        lock.phaseChanged(to: .active)
        XCTAssertFalse(lock.isLocked, "The loading picture plays first")
        lock.splashFinished()
        XCTAssertTrue(lock.isLocked)
        await lock.unlock()
        XCTAssertTrue(lock.isLocked, "A refusal keeps it locked")
        answer = true
        await settle()
        await lock.unlock()
        XCTAssertFalse(lock.isLocked)

        lock.phaseChanged(to: .background)
        time += 30
        lock.phaseChanged(to: .active)
        XCTAssertFalse(lock.isLocked)

        lock.phaseChanged(to: .background)
        time += 61
        lock.phaseChanged(to: .active)
        XCTAssertTrue(lock.isLocked)
    }

    func testStaysOutOfTheWayWhenOff() async {
        let lock = makeLock(enabled: false)
        lock.phaseChanged(to: .active)
        lock.splashFinished()
        XCTAssertFalse(lock.isLocked)
        XCTAssertEqual(askCount, 0)
        answer = false
        let message = await lock.setEnabled(true)
        XCTAssertNotNil(message)
        XCTAssertFalse(lock.isEnabled)
    }

    private func settle() async { for _ in 0..<5 { await Task.yield() } }

    private func makeLock(enabled: Bool) -> AppLock {
        let defaults = UserDefaults(suiteName: "AppLockTests")!
        defaults.removePersistentDomain(forName: "AppLockTests")
        defaults.set(enabled, forKey: "appLock.isEnabled")
        return AppLock(defaults: defaults, now: { self.time }, showsCover: false, authenticate: {
            self.askCount += 1
            return self.answer
        })
    }
}
