import SwiftUI
import BackgroundTasks
import MailboxCore

@main
struct MailboxApp: App {
    @State private var model = MailboxModel()
    @Environment(\.scenePhase) private var scenePhase

    static let refreshTaskID = "co.capemount.mailbox.refresh"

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
            .tint(Palette.ink)
            .preferredColorScheme(.light)
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    model.startAutoRefresh()
                    if model.hasAccounts { model.requestNotificationsIfNeeded() }
                case .background:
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
