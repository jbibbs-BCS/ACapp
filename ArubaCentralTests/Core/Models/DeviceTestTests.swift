import XCTest
@testable import ArubaCentral

@MainActor
final class DeviceTestTests: XCTestCase {
    func testPing() {
        let good = result(.ping, #"{"resolvedIp":"10.1.1.10","transmittedPacketsCount":"5","receivedPacketsCount":"5","averageRoundTripTimeMilliseconds":"0.464"}"#)
        XCTAssertEqual(good.verdict, .good)
        XCTAssertEqual(good.facts.first { $0.label == "Replies" }?.value, "5 of 5")
        XCTAssertEqual(result(.ping, #"{"transmittedPacketsCount":"5","receivedPacketsCount":"0"}"#).headline, "No reply")
        XCTAssertEqual(result(.ping, #"{"transmittedPacketsCount":5,"receivedPacketsCount":3}"#).verdict, .bad)
        XCTAssertEqual(result(.ping, "{}").verdict, .neutral, "Missing numbers are not a success")
    }

    func testTracerouteDropsSilentTailAndReadsTextNulls() {
        let trace = result(.traceroute, #"""
        {"resolvedIp":"142.251.46.164","hops":[
          {"hop":"1","probes":[{"responseTimeMilliseconds":"33.799 ms","ipAddress":"null","reverseDnsResolution":"10.27.113.225"},
                               {"responseTimeMilliseconds":"0.942 ms","ipAddress":"null","reverseDnsResolution":"10.27.113.225"}]},
          {"hop":"2","probes":[{"responseTimeMilliseconds":"*","ipAddress":"null","reverseDnsResolution":"null"}]}]}
        """#)
        XCTAssertEqual(trace.facts.count, 1)
        XCTAssertTrue(trace.facts[0].value.hasPrefix("10.27.113.225, 0"), trace.facts[0].value)
        XCTAssertEqual(trace.headline, "Last answer came from hop 1")
        XCTAssertNotNil(trace.note)
    }

    func testCable() {
        XCTAssertEqual(cable("Good", "Good").verdict, .good)
        XCTAssertEqual(cable("Good", "Open").verdict, .bad)
        XCTAssertEqual(cable("Open", "Open").verdict, .neutral)
        XCTAssertEqual(result(.cable, #"{"results":[]}"#).verdict, .neutral)
    }

    func testDestinationsAreChecked() {
        XCTAssertEqual(TestDestination.clean(" www.example.com "), "www.example.com")
        XCTAssertEqual(TestDestination.clean("10.0.0.1"), "10.0.0.1")
        for bad in ["", "a b", "x;reboot", "-c 100", "$(id)", "a/b"] { XCTAssertNil(TestDestination.clean(bad), bad) }
    }

    func testCableTestOnAnUplinkNeedsThePortTyped() async throws {
        let client = MockCentralAPIClient()
        let port = SwitchInterface(portId: "1/1/4", status: .up, speed: nil, vlan: nil, neighbour: nil, txBytes: nil, rxBytes: nil)
        let sw = CentralSwitch(serial: "SW1", name: "Core", model: "6300M", status: .up, ipAddress: nil, macAddress: nil,
                               firmware: nil, uptime: nil, site: "HQ", stackId: nil)
        let target = try XCTUnwrap(PortBounceTarget(sw))
        let sut = DeviceTestViewModel(kind: .cable, target: DeviceTestTarget(target), port: port,
                                      warning: "Uplink", apiClient: client)
        await sut.run()
        XCTAssertEqual(client.testInputs, [])
        sut.typedPort = "1/1/4"
        await sut.run()
        XCTAssertEqual(client.testInputs, ["1/1/4"])
        XCTAssertEqual(sut.state, .unfinished)
    }

    func testEventReadsCentralsFields() throws {
        let json = #"{"eventIdentifier":"e1","timeAt":"2025-08-06T12:34:56.124Z","eventName":"Client 802.1x Radius Timeout","description":"-","reason":"Authentication timeout","severity":"negative"}"#
        let event = try JSONDecoder().decode(NetworkEvent.self, from: Data(json.utf8))
        XCTAssertEqual(event.detail, "Authentication timeout")
        XCTAssertEqual(event.tone, .negative)
        XCTAssertEqual(event.date.timeIntervalSince1970, 1_754_483_696.124, accuracy: 0.01)
    }

    private func cable(_ first: String, _ second: String) -> DeviceTestResult {
        result(.cable, #"{"results":[{"interfaceName":"1/1/1","cablePairDiagnostics":[{"pairName":"1-2","length":"0","status":"\#(first)"},{"pairName":"3-6","length":"0","status":"\#(second)"}]}]}"#)
    }

    private func result(_ kind: DeviceTestKind, _ json: String) -> DeviceTestResult {
        let output = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        XCTAssertNotNil(output)
        return DeviceTestResult(kind: kind, output: output ?? [:])
    }
}
