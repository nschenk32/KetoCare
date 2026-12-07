import LocalAuthentication
import SwiftUI

/// Optional Face ID / Touch ID / passcode lock, set per phone. When on, the app locks whenever it
/// leaves the foreground, and its contents are hidden in the app switcher.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()

    @Published var isEnabled: Bool {
        didSet { SharedDefaults.store.set(isEnabled, forKey: SharedDefaults.Key.appLockEnabled) }
    }
    @Published private(set) var isLocked: Bool
    @Published var isObscured = false
    @Published var lastError: String?
    /// Prompt automatically only once per lock (after launch or returning from the background), so
    /// cancelling the prompt doesn't immediately bring it back.
    private var shouldAutoPrompt: Bool

    init() {
        let enabled = SharedDefaults.store.bool(forKey: SharedDefaults.Key.appLockEnabled)
        isEnabled = enabled
        isLocked = enabled
        shouldAutoPrompt = enabled
    }

    func autoPromptIfNeeded() {
        guard isLocked, shouldAutoPrompt else { return }
        shouldAutoPrompt = false
        Task { await unlock() }
    }

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    /// Whether this phone can lock at all (needs a device passcode).
    var isAvailable: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func lock() { if isEnabled { isLocked = true; shouldAutoPrompt = true } }

    func unlock() async {
        guard isLocked else { return }
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Cancel"
        do {
            // Falls back to the device passcode if Face ID fails or isn't set up.
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock CareLog")
            if ok { isLocked = false; lastError = nil }
        } catch {
            lastError = (error as? LAError)?.code == .userCancel ? nil : error.localizedDescription
        }
    }

    /// Turning the lock on asks for authentication first, so nobody locks themselves out by accident.
    func setEnabled(_ on: Bool) async {
        if !on { isEnabled = false; isLocked = false; return }
        let ctx = LAContext()
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn on the app lock")
            if ok { isEnabled = true; isLocked = false }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

/// Covers the app while locked (and in the app switcher when the lock is on).
struct LockOverlay: View {
    @ObservedObject var lock: AppLock

    var body: some View {
        if lock.isEnabled && (lock.isLocked || lock.isObscured) {
            ZStack {
                Rectangle().fill(.regularMaterial).ignoresSafeArea()
                VStack(spacing: 16) {
                    Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("CareLog is locked").font(.title3.weight(.semibold))
                    if lock.isLocked {
                        Button { Task { await lock.unlock() } } label: {
                            Label("Unlock with \(lock.biometryName)", systemImage: "faceid").padding(.horizontal, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        if let e = lock.lastError { Text(e).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    }
                }
                .padding()
            }
            .transition(.opacity)
        }
    }
}
