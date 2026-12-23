@preconcurrency import Foundation

/// Whose history to read. Raw values are the API's own.
enum EventContext: String {
    case accessPoint = "ACCESS_POINT", networkSwitch = "SWITCH"
    case wirelessClient = "WIRELESS_CLIENT", wiredClient = "WIRED_CLIENT"
}

/// Something Central recorded about a device or client.
struct NetworkEvent: Decodable, Identifiable, Equatable {
    enum Tone { case positive, negative, neutral }

    let id: String
    let date: Date
    let name: String
    let detail: String?
    let tone: Tone

    private enum CodingKeys: String, CodingKey {
        case eventIdentifier, timeAt, eventName, description, reason, severity
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            (try? c.decode(String.self, forKey: key)).flatMap { ClientDetails.meaningful($0) }
        }
        let name = text(.eventName) ?? "Event"
        let date = text(.timeAt).flatMap { CentralDate.parse($0) } ?? .distantPast
        self.name = name
        self.date = date
        id = text(.eventIdentifier) ?? "\(name)-\(date.timeIntervalSince1970)"
        detail = text(.description) ?? text(.reason)
        switch text(.severity)?.lowercased() {
        case "positive": tone = .positive
        case "negative": tone = .negative
        default:         tone = .neutral
        }
    }
}

/// A wireless client moving from one access point to another.
struct ClientRoam: Decodable, Identifiable, Equatable {
    let date: Date
    let from: String?
    let to: String?
    let band: String?
    let milliseconds: String?

    var id: String { "\(date.timeIntervalSince1970)-\(from ?? "")-\(to ?? "")-\(band ?? "")" }

    private enum CodingKeys: String, CodingKey { case occurredAt, sourceAp, destinationAp, radioBand, roamTime }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            (try? c.decode(String.self, forKey: key)).flatMap { ClientDetails.meaningful($0) }
        }
        date = text(.occurredAt).flatMap { CentralDate.parse($0) } ?? .distantPast
        from = text(.sourceAp)
        to = text(.destinationAp)
        band = text(.radioBand)
        milliseconds = text(.roamTime)
    }
}

enum CentralDate {
    /// "2025-08-06T12:34:56.124Z", with or without the fraction.
    nonisolated static func parse(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date.ISO8601FormatStyle().parse(text))
    }

    static func text(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
}
