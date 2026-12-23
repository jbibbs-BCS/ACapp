import XCTest
@testable import ArubaCentral

@MainActor
final class TrendTests: XCTestCase {
    func testAccessPointShape() throws {
        let reply = try decode(#"{"graph":{"keys":["tx","rx"],"samples":[{"data":[10,12],"timestamp":"2022-07-30T20:05:00Z"},{"data":[1,2],"timestamp":"2022-07-30T20:00:00Z"}]}}"#)
        let trend = reply.trend(for: .traffic, from: .accessPoint(serial: "AP1"))
        XCTAssertEqual(trend.series.map(\.name), ["Sent", "Received"])
        XCTAssertEqual(trend.series[0].points.map(\.value), [1, 10], "Oldest first")
        XCTAssertEqual(trend.unit, .bitsPerSecond)
    }

    func testStackTakesTheBusiestMemberAndAddsPower() throws {
        let reply = try decode(#"""
        {"keys":["cpuUtilization","poeConsumption"],"switchMetrics":[
          {"serialNumber":"A","samples":[{"data":[20,100],"timestamp":1764592073958}]},
          {"serialNumber":"B","samples":[{"data":[70,50],"timestamp":1764592073958}]}]}
        """#)
        let stack = TrendSource.networkSwitch(id: "S1")
        XCTAssertEqual(reply.trend(for: .load, from: stack).series.map { $0.points.map(\.value) }, [[70]])
        XCTAssertEqual(reply.trend(for: .power, from: stack).series.map { $0.points.map(\.value) }, [[150]])
    }

    func testWrappedStackReplyWithMembersSecondsApart() throws {
        let reply = try decode(#"""
        {"response":{"keys":["poeAvailable","poeConsumption"],"switchMetrics":[
          {"switchRole":"Conductor","samples":[{"data":[740,100],"timestamp":1764592200000},{"data":[740,110],"timestamp":1764592500000}]},
          {"switchRole":"Member","samples":[{"data":[740,60],"timestamp":1764592215000}]}]}}
        """#)
        let trend = reply.trend(for: .power, from: .networkSwitch(id: "S1"))
        XCTAssertEqual(trend.latest("In use"), 160, "The newest slot lacks a member, so it isn't shown as a drop")
        XCTAssertEqual(trend.latest("Available"), 1_480)
    }

    func testClientShapeDropsEmptyKinds() throws {
        let reply = try decode(#"{"keys":["Wired","Wireless","Remote"],"samples":[{"data":[2,4,0],"ts":"2025-08-29T03:45:00Z"}]}"#)
        XCTAssertEqual(reply.trend(for: .clients, from: .site(id: "1")).series.map(\.name), ["Wired", "Wireless"])
    }

    func testNumbersJoinedInOneText() throws {
        let reply = try decode(#"{"keys":["rxBytes,inErrors"],"samples":[{"data":["27.0,36.0"],"timestamp":1764592073958}]}"#)
        let port = TrendSource.port(switchId: "S", port: "1/1/1")
        XCTAssertEqual(reply.trend(for: .traffic, from: port).series.first?.points.first?.value, 27)
        XCTAssertEqual(reply.trend(for: .errors, from: port).series.first?.points.first?.value, 36)
    }

    func testNumbersAsTextKeepTheirPlaceAfterAnEmptyOne() throws {
        let reply = try decode(#"{"response":{"keys":["cpuUtilization","memoryUtilization","systemTemperature","poeAvailable","poeConsumption"],"switchMetrics":[{"samples":[{"data":["12","34","","740","91.5"],"timestamp":1797910200000}]}]}}"#)
        XCTAssertEqual(reply.trend(for: .load, from: .networkSwitch(id: "S")).latest("CPU"), 12)
        XCTAssertEqual(reply.trend(for: .power, from: .networkSwitch(id: "S")).latest("In use"), 91.5)
    }

    func testPortShowsPoEAndWhyItIsDown() throws {
        let json = #"{"id":"SW1:1/1/7","operStatus":"Down","poeStatus":"Enabled","poeClass":"Class4","errorReason":"None"}"#
        let port = try JSONDecoder().decode(SwitchInterface.self, from: Data(json.utf8))
        XCTAssertEqual(port.poeText, "Enabled, class 4")
        XCTAssertNil(port.errorReason)
    }

    func testAOSSwitchReplies() throws {
        let power = try JSONDecoder().decode([PortPower].self, from: Data(#"[{"id":"x","interfaceId":"SW1:2/8","powerDeniedCount":0,"powerDrawnInWatts":6}]"#.utf8))
        XCTAssertEqual(PortPower.byPort(power)["2/8"]?.watts, 6)

        let reply = try decode(#"{"response":{"keys":["rxBytes","txBytes","inErrors","outErrors","inDiscards","inCrcErrors"],"samples":[{"data":["10","20","1","2","4","1"],"timestamp":1797910200000}]}}"#)
        let port = TrendSource.port(switchId: "S", port: "2/8")
        XCTAssertEqual(reply.trend(for: .traffic, from: port).latest("Received"), 10)
        XCTAssertEqual(reply.trend(for: .errors, from: port).latest("Errors"), 3, "CRC errors are one kind of input error, not extra ones")
        XCTAssertEqual(reply.trend(for: .errors, from: port).latest("Discards"), 4)
    }

    func testPortPowerKeepsTheNewestReading() throws {
        let json = #"[{"name":"SW1:1/1/7","powerDrawnInWatts":"5.0","timestamp":2},{"name":"1/1/7","powerDrawnInWatts":3,"timestamp":1}]"#
        let readings = try JSONDecoder().decode([PortPower].self, from: Data(json.utf8))
        XCTAssertEqual(PortPower.byPort(readings)["1/1/7"]?.watts, 5)
    }

    func testGraphStartsAtZeroAndReadsTheNearestMoment() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let line = TrendSeries(name: "Sent", points: [TrendPoint(date: start, value: 10),
                                                      TrendPoint(date: start.addingTimeInterval(300), value: 50)])
        let trend = Trend(unit: .bytes, series: [line])
        XCTAssertEqual(trend.valueRange.lowerBound, 0)
        XCTAssertGreaterThan(trend.valueRange.upperBound, 50)
        XCTAssertEqual(trend.readings(near: start.addingTimeInterval(200)).first?.point.value, 50)
        XCTAssertEqual(Trend(unit: .percent, series: [line]).valueRange, 0...100)
    }

    func testScannedLabels() {
        XCTAssertEqual(DeviceCode.candidates(in: " CNABC12345 "), ["CNABC12345"])
        XCTAssertEqual(DeviceCode.candidates(in: "https://x.co/a?sn=CNABC12345").last, "CNABC12345")
        XCTAssertEqual(DeviceCode.candidates(in: "12"), [])
    }

    private func decode(_ json: String) throws -> TrendReply { try JSONDecoder().decode(TrendReply.self, from: Data(json.utf8)) }
}
