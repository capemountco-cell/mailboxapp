import SwiftUI
import UserNotifications
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

extension Notification.Name {
    /// Open one email (object: the message id) — from the menu bar or a tapped notification.
    static let mailboxOpenMessage = Notification.Name("mailboxOpenMessage")
}

/// Makes Mailbox's notifications behave well on iPhone and Mac:
/// they still show while the app is open, and tapping one opens that email.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    static let mailCategory = "mail"

    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // Buttons under a new-mail notification (press and hold it): one tap, no need to open Mailbox.
        let mail = UNNotificationCategory(
            identifier: Self.mailCategory,
            actions: [
                UNNotificationAction(identifier: "archive", title: "Archive", options: [],
                                     icon: UNNotificationActionIcon(systemImageName: "archivebox")),
                UNNotificationAction(identifier: "noise", title: "Send sender to Noise", options: [],
                                     icon: UNNotificationActionIcon(systemImageName: "tray.2")),
                UNNotificationAction(identifier: "block", title: "Block sender", options: [.destructive],
                                     icon: UNNotificationActionIcon(systemImageName: "hand.raised")),
            ],
            intentIdentifiers: [])
        center.setNotificationCategories([mail])
    }

    // Show the banner and play the sound even when Mailbox is the app in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // A delivered package stays quiet even with Mailbox open: Notification Center only.
        if notification.request.identifier.hasPrefix("package-") { completionHandler([.list]); return }
        completionHandler([.banner, .list, .sound, .badge])
    }

    // Tapping "DocuSign · Lease renewal" opens that email.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        if id.hasPrefix("mail-"), ["archive", "noise", "block"].contains(action) {
            // A button under the notification: do it without opening the email.
            let messageID = String(id.dropFirst("mail-".count))
            Task { @MainActor in
                MailboxModel.current?.performFromNotification(action, messageID: messageID)
                // Give the change a moment to reach the email server before the app sleeps again.
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                // The app may be ended once it sleeps: write the change now, not in the background.
                MailboxModel.current?.saveNow()
                completionHandler()
            }
            return
        }
        for prefix in ["mail-", "snooze-", "package-"] where id.hasPrefix(prefix) && !id.hasPrefix("mail-more-") {
            let messageID = String(id.dropFirst(prefix.count))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NotificationCenter.default.post(name: .mailboxOpenMessage, object: messageID)
            }
        }
        #if os(iOS)
        // "Renew Mailbox": open Sideload on this iPhone to install the newest Mailbox.
        if id.hasPrefix("expiry-") {
            DispatchQueue.main.async {
                UIApplication.shared.open(URL(string: "sideload://update")!) { opened in
                    if !opened { UIApplication.shared.open(URL(string: "https://mailbox.omniiii.com/update")!) }
                }
            }
        }
        #endif
        #if os(macOS)
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
        #endif
        completionHandler()
    }
}

/// Settings › Notifications: shows whether notifications are on, and sends a test one.
struct NotificationSettingsRow: View {
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var sent = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle().fill(isOn ? Color(hex: 0x3F7A47) : Palette.ink3).frame(width: 8, height: 8)
                Text(statusText).font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                Spacer()
            }
            Text("Mailbox notifies you about important email, bank, security and account alerts, and snoozed emails coming back.")
                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if status == .notDetermined {
                    Button("Turn on notifications") { request() }.buttonStyle(PillButtonStyle(kind: .secondary))
                } else if !isOn {
                    Button("Open system settings") { openSystemSettings() }.buttonStyle(PillButtonStyle(kind: .secondary))
                } else {
                    Button(sent ? "Sent — check in a few seconds" : "Send a test notification") { sendTest() }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                        .disabled(sent)
                }
            }
        }
        .task { await refresh() }
    }

    private var isOn: Bool {
        #if os(iOS)
        if status == .ephemeral { return true }
        #endif
        return status == .authorized || status == .provisional
    }

    private var statusText: String {
        switch status {
        case .notDetermined: return "Notifications aren’t set up yet"
        case .denied: return "Notifications are off"
        default: return "Notifications are on"
        }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func request() {
        UserDefaults.standard.set(true, forKey: "notificationsAsked")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            Task { @MainActor in await refresh() }
        }
    }

    /// A sample arrives in 5 seconds, so you can lock the phone or switch apps to see it.
    private func sendTest() {
        let content = UNMutableNotificationContent()
        content.title = "Mailbox"
        content.body = "Notifications are working. You’ll hear from us only when an email needs you."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "test-\(Date().timeIntervalSince1970)", content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        UNUserNotificationCenter.current().add(request)
        sent = true
        Task { try? await Task.sleep(nanoseconds: 6_000_000_000); sent = false }
    }

    private func openSystemSettings() {
        #if canImport(UIKit)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { openURL(url) }
        #endif
    }
}
