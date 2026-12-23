import Combine
import LocalAuthentication
import SwiftUI

/// Asks for Face ID, Touch ID or the passcode at launch and after a minute away, when turned on.
///
/// The cover is a window of its own because sheets would sit on top of anything drawn in the app's.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isLocked = false

    private static let key = "appLock.isEnabled"
    private static let grace: TimeInterval = 60

    private let defaults: UserDefaults
    private let now: () -> Date
    private let showsCover: Bool
    /// True if the person proved who they are, nil if this device has no way to ask.
    private let authenticate: () async -> Bool?
    private var hasStarted = false
    private var isAsking = false
    private var leftAt: Date?
    private var windows: [UIWindow] = []

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init, showsCover: Bool = true,
         authenticate: (() async -> Bool?)? = nil) {
        self.defaults = defaults
        self.now = now
        self.showsCover = showsCover
        self.authenticate = authenticate ?? { await AppLock.askDevice() }
        isEnabled = defaults.bool(forKey: Self.key)
    }

    static func askDevice() async -> Bool? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return nil }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock the network app")) ?? false
    }

    /// Turning it on or off needs the same proof as unlocking. Returns why it couldn't, if it couldn't.
    func setEnabled(_ enabled: Bool) async -> String? {
        switch await authenticate() {
        case true?:
            isEnabled = enabled
            defaults.set(enabled, forKey: Self.key)
            return nil
        case false?:
            return "That wasn\u{2019}t confirmed, so nothing changed."
        case nil:
            return "Set a passcode on this device first."
        }
    }

    func phaseChanged(to phase: ScenePhase) {
        switch phase {
        case .background:
            guard isEnabled else { return }
            if leftAt == nil { leftAt = now() }
            cover()     // also hides the screen from the app switcher
        case .active:
            let away = leftAt.map { now().timeIntervalSince($0) }
            leftAt = nil
            let isLaunch = !hasStarted
            hasStarted = true
            guard isEnabled else { return }
            if isLocked {
                // Asking makes the app inactive for a moment, so only a real return asks again.
                if away != nil { Task { await unlock() } }
            } else if isLaunch || (away ?? 0) >= Self.grace {
                isLocked = true
                cover()
                Task { await unlock() }
            } else {
                uncover()
            }
        default:
            break
        }
    }

    func unlock() async {
        guard isLocked, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        // With the passcode removed from the device there is nothing to ask for.
        guard await authenticate() ?? true else { return }
        isLocked = false
        uncover()
    }

    private func cover() {
        guard showsCover, windows.isEmpty else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            window.rootViewController = UIHostingController(rootView: LockView(lock: self))
            window.isHidden = false
            windows.append(window)
        }
    }

    private func uncover() {
        windows.forEach { $0.isHidden = true }
        windows = []
    }
}

private struct LockView: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        VStack(spacing: 24) {
            BrandMarkView(size: 96)
            if lock.isLocked {
                Button("Unlock", systemImage: "lock.open") { Task { await lock.unlock() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.brandAccent)
                    .foregroundStyle(Color.onAccent)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .ignoresSafeArea()
    }
}
