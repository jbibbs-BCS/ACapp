import XCTest
@testable import ArubaCentral

final class ClientSearchMatcherTests: XCTestCase {

    func testNormalizeMACRemovesSupportedSeparators() {
        XCTAssertEqual(ClientSearchMatcher.normalizedMAC("AA-BB.CC:DD EE FF"), "aabbccddeeff")
    }

    func testCompleteMACRequiresExactlyTwelveHexCharacters() {
        XCTAssertTrue(ClientSearchMatcher.isCompleteMAC("aa-bb-cc-dd-ee-ff"))
        XCTAssertFalse(ClientSearchMatcher.isCompleteMAC("aa:bb:cc"))
        XCTAssertFalse(ClientSearchMatcher.isCompleteMAC("AP-CAFE-FACADE-1"))
    }

    func testMACSearchTermIgnoresNamesIPsAndShortNumbers() {
        XCTAssertEqual(ClientSearchMatcher.macSearchTerm(" AA-BB.cc "), "aabbcc")
        XCTAssertEqual(ClientSearchMatcher.macSearchTerm("112233445566"), "112233445566")
        ["AP-Lobby", "10.0.1.25", "1234", "", ":"].forEach {
            XCTAssertNil(ClientSearchMatcher.macSearchTerm($0), "Expected no MAC term for \($0)")
        }
    }
}
