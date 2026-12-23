import Combine
import Foundation

/// How many calls this device has made to Central today, and what Central says is left for the
/// whole account. Everyone's devices, and any other tool, share the account's limit.
@MainActor
final class APIUsage: ObservableObject {
    static let shared = APIUsage()

    @Published private(set) var calls = 0
    /// The same calls by what they were for.
    @Published private(set) var callsByKind: [String: Int] = [:]
    /// Calls avoided because a recent answer was reused.
    @Published private(set) var saved = 0
    /// From Central's reply headers. Nil while it sends none.
    @Published private(set) var remainingToday: Int?
    @Published private(set) var dailyLimit: Int?

    private let defaults: UserDefaults
    private let now: () -> Date
    private var day = ""

    private static let dayKey = "apiUsage.day", callsKey = "apiUsage.calls", savedKey = "apiUsage.saved"
    private static let kindsKey = "apiUsage.kinds"

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        day = defaults.string(forKey: Self.dayKey) ?? ""
        calls = defaults.integer(forKey: Self.callsKey)
        saved = defaults.integer(forKey: Self.savedKey)
        callsByKind = defaults.dictionary(forKey: Self.kindsKey) as? [String: Int] ?? [:]
        startNewDayIfNeeded()
    }

    func recordCall(to path: String = "") {
        startNewDayIfNeeded()
        calls += 1
        callsByKind[Self.kind(of: path), default: 0] += 1
        defaults.set(calls, forKey: Self.callsKey)
        defaults.set(callsByKind, forKey: Self.kindsKey)
    }

    /// What a call was for, in the app's own words. Serial numbers and addresses are never kept.
    static func kind(of path: String) -> String {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 3 else { return "Other" }
        let isList = parts.count == 3
        switch (parts[0], parts[2]) {
        case ("network-notifications", _):              return "Alerts"
        case ("network-troubleshooting", _):            return "Actions"
        case ("network-monitoring", "sites-health"):    return "Site health"
        case ("network-monitoring", "aps"):             return isList ? "Access point list" : "Access point pages"
        case ("network-monitoring", "switches"):        return isList ? "Switch list" : "Switch pages"
        case ("network-monitoring", "clients"):         return isList ? "Client lists" : "Client pages"
        default:                                        return "Other"
        }
    }

    func recordSaved() {
        startNewDayIfNeeded()
        saved += 1
        defaults.set(saved, forKey: Self.savedKey)
    }

    func read(_ response: HTTPURLResponse) {
        if let left = response.value(forHTTPHeaderField: "X-RateLimit-Remaining-day").flatMap(Int.init) { remainingToday = left }
        if let limit = response.value(forHTTPHeaderField: "X-RateLimit-Limit-day").flatMap(Int.init) { dailyLimit = limit }
    }

    func startNewDayIfNeeded() {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: now())
        let today = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        guard today != day else { return }
        day = today
        remainingToday = nil
        defaults.set(today, forKey: Self.dayKey)
        reset()
    }

    func reset() {
        calls = 0
        saved = 0
        callsByKind = [:]
        defaults.removeObject(forKey: Self.kindsKey)
        defaults.set(0, forKey: Self.callsKey)
        defaults.set(0, forKey: Self.savedKey)
    }
}
