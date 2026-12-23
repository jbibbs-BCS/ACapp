import Foundation

/// Ports arranged as they sit on the front of the switch: odd above even, twelve across.
struct PortFaceplate {
    struct Section: Identifiable {
        /// The shared start of its port names, such as "2/1" for member 2.
        let prefix: String
        let blocks: [Block]

        var id: String { prefix }
    }

    struct Block: Identifiable {
        let id: Int
        /// Twelve across, top row first. A gap is nil.
        let cells: [Cell]
    }

    struct Cell: Identifiable {
        let id: Int
        let port: SwitchInterface?
    }

    static let columns = 12

    let sections: [Section]
    /// Trunks, VLAN interfaces and the like, which have no place on the front panel.
    let others: [SwitchInterface]
    /// Every interface in reading order, for stepping from one to the next.
    let ordered: [SwitchInterface]

    init(_ ports: [SwitchInterface]) {
        let physical = ports.filter { Self.isPhysical($0.portId) }
        others = ports.filter { !Self.isPhysical($0.portId) }
            .sorted { $0.portId.localizedStandardCompare($1.portId) == .orderedAscending }
        let natural = physical.sorted { $0.portId.localizedStandardCompare($1.portId) == .orderedAscending }
        ordered = natural + others
        sections = Dictionary(grouping: physical) { Self.prefix(of: $0.portId) }
            .map { prefix, ports in
                let sorted = ports.sorted { $0.portId.localizedStandardCompare($1.portId) == .orderedAscending }
                let blocks = stride(from: 0, to: sorted.count, by: Self.columns * 2).map { start in
                    Self.block(id: start, Array(sorted[start..<min(start + Self.columns * 2, sorted.count)]))
                }
                return Section(prefix: prefix, blocks: blocks)
            }
            .sorted { $0.prefix.localizedStandardCompare($1.prefix) == .orderedAscending }
    }

    /// The port a client reports, whichever way it is written.
    static func port(matching text: String?, in ports: [SwitchInterface]) -> SwitchInterface? {
        guard let text else { return nil }
        if let exact = ports.first(where: { $0.interfaceId == text }) { return exact }
        let matches = ports.filter { $0.portId.caseInsensitiveCompare(SwitchInterface.plainPort(text)) == .orderedSame }
        return matches.count == 1 ? matches[0] : nil
    }

    /// "14" from "1/1/14".
    static func shortName(_ portId: String) -> String {
        portId.split(separator: "/").last.map(String.init) ?? portId
    }

    private static func prefix(of portId: String) -> String {
        portId.split(separator: "/").dropLast().joined(separator: "/")
    }

    /// "14", "A3", "1/14", "1/1/14" and "1/1/49:1".
    private static func isPhysical(_ portId: String) -> Bool {
        portId.range(of: #"^([0-9]+/){0,2}[A-Za-z]?[0-9]+(:[0-9]+)?$"#, options: .regularExpression) != nil
    }

    private static func block(id: Int, _ ports: [SwitchInterface]) -> Block {
        let top = ports.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        let bottom = ports.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
        var padded = top.map(Optional.some)
        padded += Array(repeating: nil, count: columns - top.count)
        padded += bottom.map(Optional.some)
        return Block(id: id, cells: padded.enumerated().map { Cell(id: $0.offset, port: $0.element) })
    }
}

extension SwitchInterface {
    var speedText: String? {
        guard let speed, speed > 0 else { return nil }
        // Bits per second from the interface list; small values are already megabits.
        let megabits = speed >= 1_000_000 ? speed / 1_000_000 : speed
        return megabits >= 1_000
            ? "\((Double(megabits) / 1_000).formatted(.number.precision(.fractionLength(0...1)))) Gbps"
            : "\(megabits) Mbps"
    }
}
