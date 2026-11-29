import SwiftUI
import MailboxCore

@main
struct MailboxApp: App {
    @State private var model = MailboxModel()
    @Environment(\.scenePhase) private var scenePhase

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
            .tint(Palette.blue)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.startAutoRefresh() }
            }
        }
    }
}
