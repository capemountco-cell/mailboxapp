import SwiftUI
import ServiceManagement
import MailboxCore

@main
struct MailboxMacApp: App {
    @State private var model = MailboxModel()

    var body: some Scene {
        Window("Mailbox", id: "main") {
            Group {
                if model.hasAccounts { MacRootView() } else { OnboardingView() }
            }
            .environment(model)
            .tint(Palette.ink)
            .preferredColorScheme(.light)
            .frame(minWidth: 900, minHeight: 600)
            .onAppear { model.startAutoRefresh(every: 120) }
        }
        .defaultSize(width: 1180, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Email") { NotificationCenter.default.post(name: .mailboxCompose, object: nil) }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("Mailbox") {
                Button("Check for New Mail") { Task { await model.refresh() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
                .preferredColorScheme(.light)
                .onAppear { model.startAutoRefresh(every: 120) }
        } label: {
            MenuBarLabel(summary: model.summary)
        }
        .menuBarExtraStyle(.window)

        Settings {
            NavigationStack { SettingsView() }
                .environment(model)
                .preferredColorScheme(.light)
                .frame(width: 560, height: 640)
        }
    }
}

extension Notification.Name {
    static let mailboxCompose = Notification.Name("mailboxCompose")
    static let mailboxShowNoise = Notification.Name("mailboxShowNoise")
    /// The menu bar asks the main window to open one email (object: the message id).
    static let mailboxOpenMessage = Notification.Name("mailboxOpenMessage")
}

struct MenuBarLabel: View {
    let summary: InboxSummary

    var body: some View {
        // The app icon's envelope (square, heavy strokes), drawn whole for the menu bar.
        // A dot means something important is waiting; the number is how many.
        if summary.important + summary.alerts > 0 {
            Image("mb-menubar-badge").renderingMode(.template)
            Text("\(summary.important + summary.alerts)")
        } else if summary.unread > 0 {
            Image("mb-menubar").renderingMode(.template)
            Text("\(summary.unread)")
        } else {
            Image("mb-menubar").renderingMode(.template)
        }
    }
}

struct LaunchAtLoginToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open at login").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Keeps the menu bar counts up to date from the moment you sign in.")
                        .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                }
            }
            .tint(Palette.blue)
            .onChange(of: enabled) { _, on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    problem = nil
                } catch {
                    problem = "macOS didn’t allow this. You can add Mailbox in System Settings → General → Login Items."
                }
            }
            if let problem { Text(problem).font(.system(.footnote)).foregroundStyle(Palette.trash) }
        }
    }
}
