import SwiftUI
import UserNotifications

/// Sideloaded apps never update themselves, so the iPhone app checks whether a newer build is
/// out and shows one quiet line that opens Sideload to install it.
@MainActor @Observable
final class PhoneUpdate {
    static let shared = PhoneUpdate()
    private(set) var newerBuild: Int?

    private var ownBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    func check() async {
        // Builds made by hand (build 1) don't compare with released ones.
        guard ownBuild > 1, let url = URL(string: "https://mailbox.omniiii.com/api/mac-update") else { return }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let build = obj["build"] as? Int else { return }
        // Newer only when Mailbox's own code changed: a release that only changed Sideload
        // has a higher build number but the same fingerprint.
        let ownHash = (Bundle.main.infoDictionary?["MailboxSourceHash"] as? String ?? "").lowercased()
        if let latestHash = (obj["ipa_hash"] as? String)?.lowercased(), !ownHash.isEmpty, !ownHash.hasPrefix("$") {
            newerBuild = build > ownBuild && latestHash != ownHash ? build : nil
        } else {
            newerBuild = build > ownBuild ? build : nil
        }
    }
}

struct PhoneUpdateLine: View {
    @Environment(\.openURL) private var openURL
    let build: Int

    var body: some View {
        Button {
            // Sideload for iPhone installs it straight away; without it, the page about updating with Sideload.
            openURL(URL(string: "sideload://update")!) { opened in
                if !opened { openURL(URL(string: "https://mailbox.omniiii.com/update")!) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.circle").font(.system(size: 12, weight: .semibold))
                Text("A newer Mailbox is ready · Update").font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(Palette.blue)
            .frame(height: 30)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("A newer Mailbox, build \(build), is ready. Update with Sideload")
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
    }
}

/// Apps installed with a free Apple ID stop opening after 7 days. Mailbox reads when its own
/// install runs out and reminds the person beforehand, so they can renew with Sideload in time.
enum ExpiryReminder {
    /// When this install stops opening, from its signing profile. Nil for App Store builds.
    static var expiry: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let raw = try? Data(contentsOf: url),
              let start = raw.range(of: Data("<?xml".utf8)),
              let end = raw.range(of: Data("</plist>".utf8), in: start.lowerBound..<raw.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: raw[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }

    /// Days left before Mailbox stops opening, when that's soon (2 days or less).
    static var daysLeftIfSoon: Int? {
        guard let expiry, expiry > Date() else { return nil }
        let hours = expiry.timeIntervalSinceNow / 3600
        guard hours <= 48 else { return nil }
        return max(0, Int(hours / 24))
    }

    /// Two reminders: 2 days before, and on the last morning (3 hours before at the latest).
    static func schedule() {
        guard let expiry else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["expiry-2d", "expiry-last"])
        guard expiry > Date() else { return }
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let reminders: [(String, TimeInterval, String)] = [
                ("expiry-2d", 48 * 3600, "Mailbox needs renewing in 2 days. Tap to update it with Sideload."),
                ("expiry-last", 3 * 3600, "Mailbox stops opening in a few hours. Tap to update it with Sideload now."),
            ]
            for (id, before, body) in reminders {
                let fire = expiry.addingTimeInterval(-before).timeIntervalSinceNow
                guard fire > 60 else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Renew Mailbox"
                content.body = body
                content.sound = .default
                center.add(UNNotificationRequest(identifier: id, content: content,
                                                 trigger: UNTimeIntervalNotificationTrigger(timeInterval: fire, repeats: false)))
            }
        }
    }
}

/// "Mailbox needs renewing in 1 day · Renew", in the same quiet style as the update line.
struct RenewLine: View {
    @Environment(\.openURL) private var openURL
    let days: Int

    var body: some View {
        Button {
            openURL(URL(string: "sideload://update")!) { opened in
                if !opened { openURL(URL(string: "https://mailbox.omniiii.com/update")!) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 12, weight: .semibold))
                Text(days == 0 ? "Mailbox stops opening today · Renew" : "Mailbox needs renewing in \(days) day\(days == 1 ? "" : "s") · Renew")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(Tone.warn.ink)
            .frame(height: 30)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
    }
}
