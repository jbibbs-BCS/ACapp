import Foundation

/// What a graph is about.
enum TrendSource: Hashable {
    case accessPoint(serial: String)
    /// A serial number, or the stack ID for a stack.
    case networkSwitch(id: String)
    case port(switchId: String, port: String)
    case site(id: String)

    var charts: [TrendChart] {
        switch self {
        case .accessPoint:   return [.clients, .traffic, .load]
        case .networkSwitch: return [.load, .power, .traffic, .errors]
        case .port:          return [.traffic, .errors]
        case .site:          return [.clients]
        }
    }
}

enum TrendChart: String, Identifiable {
    case clients = "Clients", traffic = "Traffic", load = "Load", power = "PoE", errors = "Errors"

    var id: String { rawValue }

    /// What the graph answers, in a sentence.
    var explanation: String {
        switch self {
        case .clients: return "How many devices were connected"
        case .traffic: return "How much data was moving"
        case .load:    return "How hard the device was working"
        case .power:   return "Power supplied to connected devices, against what the switch can give"
        case .errors:  return "Damaged or dropped frames. A steady zero is ideal"
        }
    }
}

enum TrendPeriod: Int, CaseIterable, Identifiable {
    case threeHours = 3, day = 24, week = 168

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .threeHours: return "3 hours"
        case .day:        return "24 hours"
        case .week:       return "7 days"
        }
    }
}

struct TrendPoint: Identifiable, Equatable {
    let date: Date
    let value: Double

    var id: Date { date }
}

struct TrendSeries: Identifiable, Equatable {
    let name: String
    let points: [TrendPoint]

    var id: String { name }
}

enum TrendUnit {
    case count, percent, watts, bitsPerSecond, bytes

    /// The title of the graph's vertical axis.
    var axisTitle: String {
        switch self {
        case .count:         return "Count"
        case .percent:       return "Percent used"
        case .watts:         return "Watts"
        case .bitsPerSecond: return "Speed"
        case .bytes:         return "Data per reading"
        }
    }

    func text(_ value: Double) -> String {
        switch self {
        case .count:   return value.formatted(.number.precision(.fractionLength(0)))
        case .percent: return "\(Int(value.rounded()))%"
        case .watts:   return "\(Int(value.rounded())) W"
        case .bytes:   return Int64(value).formatted(.byteCount(style: .binary))
        case .bitsPerSecond:
            let steps: [(Double, String)] = [(1_000_000_000, "Gbps"), (1_000_000, "Mbps"), (1_000, "Kbps")]
            for (size, name) in steps where value >= size {
                return "\((value / size).formatted(.number.precision(.fractionLength(0...1)))) \(name)"
            }
            return "\(Int(value.rounded())) bps"
        }
    }
}

struct Trend: Equatable {
    let unit: TrendUnit
    let series: [TrendSeries]

    /// From zero, so that small changes don't look like big ones.
    var valueRange: ClosedRange<Double> {
        if unit == .percent { return 0...100 }
        let highest = series.flatMap(\.points).map(\.value).max() ?? 0
        return 0...max(highest * 1.1, 1)
    }

    /// Each line's reading closest to a moment.
    func readings(near date: Date) -> [(name: String, point: TrendPoint)] {
        series.compactMap { line in
            let nearest = line.points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
            return nearest.map { (name: line.name, point: $0) }
        }
    }

    func latest(_ name: String) -> Double? { series.first { $0.name == name }?.points.last?.value }
}

/// Trend replies come in three shapes with the same content: names, and rows of numbers with a time.
struct TrendReply: Decodable {
    struct Table {
        let keys: [String]
        let rows: [(date: Date, values: [Double?])]
    }

    /// One table, or one for each member of a stack.
    let tables: [Table]

    private enum CodingKeys: String, CodingKey { case keys, samples, graph, switchMetrics, response }

    private struct Graph: Decodable {
        let keys: [String]?
        let samples: [Sample]?
    }

    private struct Sample: Decodable {
        let date: Date?
        let values: [Double?]

        private enum CodingKeys: String, CodingKey { case data, timestamp, ts }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            values = ((try? c.decode([Cell].self, forKey: .data)) ?? []).flatMap(\.values)
            let text = (try? c.decode(String.self, forKey: .timestamp)) ?? (try? c.decode(String.self, forKey: .ts))
            if let text, let parsed = CentralDate.parse(text) {
                date = parsed
            } else if let number = (try? c.decode(LooseNumber.self, forKey: .timestamp))?.value, number > 0 {
                // Milliseconds in HPE's samples.
                date = Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1_000 : number)
            } else {
                date = nil
            }
        }
    }

    /// A number, nothing, or several numbers in one text, as in HPE's "27.0,36.0".
    private struct Cell: Decodable {
        let values: [Double?]

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let number = try? c.decode(Double.self) {
                values = [number]
            } else if let text = try? c.decode(String.self) {
                // Empty texts are kept, so the numbers after them stay under their own names.
                values = text.split(separator: ",", omittingEmptySubsequences: false).map { Double($0.trimmingCharacters(in: .whitespaces)) }
            } else {
                values = [nil]
            }
        }
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.container(keyedBy: CodingKeys.self)
        // Switches wrap the whole reply in "response", which HPE's documentation doesn't show.
        if let inner = try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .response) { c = inner }
        let keys = try? c.decode([String].self, forKey: .keys)
        if let graph = try? c.decode(Graph.self, forKey: .graph) {
            tables = [Self.table(graph.keys ?? keys, graph.samples)]
        } else if let members = try? c.decode([Graph].self, forKey: .switchMetrics) {
            tables = members.map { Self.table($0.keys ?? keys, $0.samples) }
        } else {
            tables = [Self.table(keys, try? c.decode([Sample].self, forKey: .samples))]
        }
    }

    private static func table(_ keys: [String]?, _ samples: [Sample]?) -> Table {
        let names = (keys ?? []).flatMap { $0.split(separator: ",") }.map { $0.trimmingCharacters(in: .whitespaces) }
        let rows = (samples ?? []).compactMap { sample in sample.date.map { (date: $0, values: sample.values) } }
        return Table(keys: names, rows: rows)
    }

    // MARK: - Turning it into lines

    func trend(for chart: TrendChart, from source: TrendSource) -> Trend {
        switch chart {
        case .clients:
            let names = tables.flatMap(\.keys).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            let lines = names.map { name in line(name, combine: { $0.reduce(0, +) }) { $0 == name } }
            // "Remote" and the like are only worth a line when there are some.
            return Trend(unit: .count, series: lines.filter { line in line.points.contains { $0.value > 0 } })
        case .load:
            return Trend(unit: .percent, series: present([
                line("CPU", combine: { $0.max() ?? 0 }) { $0.lowercased().contains("cpu") },
                line("Memory", combine: { $0.max() ?? 0 }) { $0.lowercased().contains("memory") },
            ]))
        case .power:
            return Trend(unit: .watts, series: present([
                line("In use", combine: { $0.reduce(0, +) }) { $0.lowercased().contains("poeconsumption") },
                line("Available", combine: { $0.reduce(0, +) }) { $0.lowercased().contains("poeavailable") },
            ]))
        case .traffic:
            var unit = TrendUnit.bytes
            if case .accessPoint = source { unit = .bitsPerSecond }
            return Trend(unit: unit, series: present([
                line("Sent", combine: { $0.reduce(0, +) }) { ["tx", "txbytes"].contains($0.lowercased()) },
                line("Received", combine: { $0.reduce(0, +) }) { ["rx", "rxbytes"].contains($0.lowercased()) },
            ]))
        case .errors:
            return Trend(unit: .count, series: present([
                line("Errors", combine: { $0.reduce(0, +) }) { ["inerrors", "outerrors"].contains($0.lowercased()) },
                line("Discards", combine: { $0.reduce(0, +) }) { $0.lowercased().contains("discard") },
                line("Collisions", combine: { $0.reduce(0, +) }) { $0.lowercased().contains("collision") },
            ]))
        }
    }

    private func present(_ lines: [TrendSeries]) -> [TrendSeries] { lines.filter { !$0.points.isEmpty } }

    /// Central samples every five minutes, but stack members don't report at the same second.
    private static func slot(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 300).rounded(.down) * 300)
    }

    /// Every matching column of every table, joined where the times agree.
    private func line(_ name: String, combine: ([Double]) -> Double, matching: (String) -> Bool) -> TrendSeries {
        var values: [Date: [Double]] = [:]
        for table in tables {
            for column in table.keys.indices where matching(table.keys[column]) {
                var readings: [Date: [Double]] = [:]
                for row in table.rows where column < row.values.count {
                    if let value = row.values[column] { readings[Self.slot(row.date), default: []].append(value) }
                }
                for (date, found) in readings {
                    values[date, default: []].append(found.reduce(0, +) / Double(found.count))
                }
            }
        }
        // The newest slot may still be waiting for a member, which would look like a sudden drop.
        let sources = values.values.map(\.count).max() ?? 0
        if values.count > 1, let newest = values.keys.max(), (values[newest]?.count ?? 0) < sources { values[newest] = nil }
        let points = values.map { TrendPoint(date: $0.key, value: combine($0.value)) }.sorted { $0.date < $1.date }
        return TrendSeries(name: name, points: points)
    }
}
