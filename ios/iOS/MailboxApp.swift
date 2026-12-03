import SwiftUI
import BackgroundTasks
import MailboxCore

@main
struct MailboxApp: App {
    @State private var model = MailboxModel()
    @Environment(\.scenePhase) private var scenePhase

    static let refreshTaskID = "co.capemount.mailbox.refresh"

    init() { NotificationRouter.shared.install() }

    var body: some Scene {
        WindowGroup {
            Group {
                if model.hasAccounts {
                    RootView()
                } else {
                    OnboardingView()
                }
            }
            .environment(model)
            // Tapping anywhere outside a text box puts the keyboard away — on every screen and sheet.
            .background(TapAwayKeyboardDismisser())
            .tint(Palette.ink)
            .preferredColorScheme(.light)
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    model.startAutoRefresh()
                    model.startWatching()
                    if model.hasAccounts { model.requestNotificationsIfNeeded() }
                case .background:
                    model.stopWatching()
                    Self.scheduleBackgroundRefresh()
                default:
                    break
                }
            }
        }
        // iOS wakes the app every so often (it decides when) to check mail.
        .backgroundTask(.appRefresh(Self.refreshTaskID)) {
            Self.scheduleBackgroundRefresh()
            await model.backgroundRefresh()
        }
    }

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Adds one tap watcher to the app's window. Any tap that isn't on a text box ends typing,
/// so the keyboard goes away. The tap still reaches whatever was tapped (buttons keep working).
struct TapAwayKeyboardDismisser: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async { context.coordinator.attach(to: view.window) }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        DispatchQueue.main.async { context.coordinator.attach(to: view.window) }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var window: UIWindow?
        private lazy var tap: UITapGestureRecognizer = {
            let t = UITapGestureRecognizer(target: self, action: #selector(tapped))
            t.cancelsTouchesInView = false
            t.delegate = self
            return t
        }()

        func attach(to window: UIWindow?) {
            guard let window, window !== self.window else { return }
            self.window?.removeGestureRecognizer(tap)
            window.addGestureRecognizer(tap)
            self.window = window
        }

        @objc private func tapped() {
            window?.endEditing(true)
        }

        // Taps on a text box (or inside one) keep the keyboard up.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var v = touch.view
            while let current = v {
                if current is UITextField || current is UITextView { return false }
                v = current.superview
            }
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
