import XCTest
@testable import ArubaCentral

final class SettingsKeyboardFocusTests: XCTestCase {

    func testClientIDSubmissionMovesFocusToClientSecret() {
        XCTAssertEqual(
            SettingsCredentialField.next(after: .clientID),
            .clientSecret
        )
    }

    func testClientSecretSubmissionClearsFocus() {
        XCTAssertNil(SettingsCredentialField.next(after: .clientSecret))
    }
}
