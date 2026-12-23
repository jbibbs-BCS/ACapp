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
    /// The loading picture hides the app until it ends, so the lock waits for it.
    private var isSplashDone = false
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
            guard isEnabled else { return }
            guard isSplashDone else {
                uncover()
                return
            }
            if isLocked {
                // Asking makes the app inactive for a moment, so only a real return asks again.
                if away != nil { Task { await unlock() } }
            } else if (away ?? 0) >= Self.grace {
                lock()
            } else {
                uncover()
            }
        default:
            break
        }
    }

    /// The launch animation has played: lock now, over the same picture.
    func splashFinished() {
        guard !isSplashDone else { return }
        isSplashDone = true
        if isEnabled { lock() }
    }

    private func lock() {
        isLocked = true
        cover()
        Task { await unlock() }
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
        let old = windows
        windows = []
        UIView.animate(withDuration: 0.3) {
            old.forEach { $0.alpha = 0 }
        } completion: { _ in
            old.forEach { $0.isHidden = true }
        }
    }
}

private struct LockView: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        ZStack(alignment: .bottom) {
            SplashView(isStill: true, onFinished: {})
                .accessibilityHidden(true)
            if lock.isLocked {
                Button { Task { await lock.unlock() } } label: {
                    Label("Unlock", systemImage: "lock.open")
                        .font(.headline)
                        .foregroundStyle(Color(red: 0.012, green: 0.133, blue: 0.373))
                        .padding(.horizontal, 34)
                        .frame(minHeight: 54)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 56)
            }
        }
    }
}
