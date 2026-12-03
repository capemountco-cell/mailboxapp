import SwiftUI
import ServiceManagement
import MailboxCore

@main
struct MailboxMacApp: App {
    @NSApplicationDelegateAdaptor(MailboxAppDelegate.self) private var appDelegate
    @State private var model = MailboxModel()

    init() { NotificationRouter.shared.install() }

    var body: some Scene {
        Window("Mailbox", id: "main") {
            Group {
                if model.hasAccounts { MacRootView() } else { OnboardingView() }
            }
            .environment(model)
            .tint(Palette.ink)
            .preferredColorScheme(.light)
            .frame(minWidth: 900, minHeight: 600)
            .onAppear {
                model.startAutoRefresh(every: 60)
                model.startWatching()
                AppUpdater.shared.start()
            }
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
                .onAppear { model.startAutoRefresh(every: 60); model.startWatching() }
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

/// Puts a downloaded update in place as the app quits.
final class MailboxAppDelegate: NSObject, NSApplicationDelegate {
    /// Updates start checking the moment Mailbox launches, even when it opens straight into the menu bar
    /// (launch at login) and the main window never appears.
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppUpdater.shared.start()
            // Mail is checked and watched from launch, even when Mailbox opens straight into the menu bar
            // (launch at login) and neither the window nor the menu bar panel has been opened yet.
            if let model = MailboxModel.current {
                model.startAutoRefresh(every: 60)
                model.startWatching()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppUpdater.shared.installOnQuit() }
    }
}

extension Notification.Name {
    static let mailboxCompose = Notification.Name("mailboxCompose")
    static let mailboxShowNoise = Notification.Name("mailboxShowNoise")
}

struct MenuBarLabel: View {
    let summary: InboxSummary

    var body: some View {
        // The app icon's envelope, drawn whole and a little heavier so it reads at menu-bar size.
        // Solid envelope + number = important mail is waiting; outline + number = unread only.
        let important = summary.important + summary.alerts
        if important > 0 {
            Image("mb-menubar-fill").renderingMode(.template)
            Text("\(important)").monospacedDigit()
        } else if summary.unread > 0 {
            Image("mb-menubar").renderingMode(.template)
            Text("\(summary.unread)").monospacedDigit()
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
