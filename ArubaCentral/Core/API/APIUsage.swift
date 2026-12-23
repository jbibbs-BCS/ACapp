import Combine
import Foundation

/// How many calls this device has made to Central today, and what Central says is left for the
/// whole account. Everyone's devices, and any other tool, share the account's limit.
@MainActor
final class APIUsage: ObservableObject {
    static let shared = APIUsage()

    @Published private(set) var calls = 0
    /// Calls avoided because a recent answer was reused.
    @Published private(set) var saved = 0
    /// From Central's reply headers. Nil while it sends none.
    @Published private(set) var remainingToday: Int?
    @Published private(set) var dailyLimit: Int?

    private let defaults: UserDefaults
    private let now: () -> Date
    private var day = ""

    private static let dayKey = "apiUsage.day", callsKey = "apiUsage.calls", savedKey = "apiUsage.saved"

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        day = defaults.string(forKey: Self.dayKey) ?? ""
        calls = defaults.integer(forKey: Self.callsKey)
        saved = defaults.integer(forKey: Self.savedKey)
        startNewDayIfNeeded()
    }

    func recordCall() {
        startNewDayIfNeeded()
        calls += 1
        defaults.set(calls, forKey: Self.callsKey)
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
        calls = 0
        saved = 0
        remainingToday = nil
        defaults.set(today, forKey: Self.dayKey)
        defaults.set(0, forKey: Self.callsKey)
        defaults.set(0, forKey: Self.savedKey)
    }
}
