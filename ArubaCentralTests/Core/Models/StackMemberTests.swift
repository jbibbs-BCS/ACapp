import XCTest
@testable import ArubaCentral

@MainActor
final class StackMemberTests: XCTestCase {

    func testStatusDecodesFromEverySupportedKeyAndSpelling() throws {
        let cases: [(json: String, expected: DeviceStatus)] = [
            (#"{"serial":"SW1","status":"Up"}"#, .up),
            (#"{"serial":"SW1","operStatus":"ONLINE"}"#, .up),
            (#"{"serial":"SW1","memberStatus":"Offline"}"#, .down),
            (#"{"serial":"SW1","state":"down"}"#, .down),
            (#"{"serial":"SW1","status":"Rebooting"}"#, .unknown),
            (#"{"serial":"SW1","status":1}"#, .unknown),
            (#"{"serial":"SW1"}"#, .unknown),
        ]

        for testCase in cases {
            let member = try JSONDecoder().decode(StackMember.self, from: Data(testCase.json.utf8))
            XCTAssertEqual(member.status, testCase.expected, testCase.json)
        }
    }
}
