import Foundation

/// Everything the app keeps on disk (no passwords — those live in the Keychain).
public struct MailboxSnapshot: Codable, Sendable, Equatable {
    public var accounts: [MailAccount] = []
    public var messages: [MailMessage] = []
    public var roles: [String: MailboxRoles] = [:]
    public var spamModel = SpamModel()
    public var senderLists = SenderLists()
    /// Off until the user turns it on in Settings: nothing leaves the device by default.
    /// Existing installs keep whatever they had saved.
    public var smartSorting = false
    public var lastSync: Date?
    /// Also file Noise and Spam into folders on the mail server, so other apps stay clean. nil = on.
    public var tidyServer: Bool?
    /// The user's email rules, run top to bottom on new mail. nil = none yet.
    public var rules: [MailRule]?
    /// Set once older Noise mail has been split into Newsletters and promotions.
    public var newslettersSplit: Bool?
    /// Set once code emails that landed in Spam or Noise have been moved back to the Inbox.
    public var codesRescued: Bool?
    /// Set once account confirmations, sign-in links and password resets sorted out of the Inbox were moved back.
    public var accountMailRescued: Bool?
    /// Each server folder's UIDVALIDITY when its emails were downloaded, keyed "accountID|folder".
    public var uidValidity: [String: UInt32]?

    public init() {}
}

public final class SnapshotStore: @unchecked Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static func defaultURL(appGroup: String? = nil) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Mailbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("mailbox.json")
    }

    public func load() -> MailboxSnapshot {
        guard let data = try? Data(contentsOf: url) else { return MailboxSnapshot() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(MailboxSnapshot.self, from: data)) ?? MailboxSnapshot()
    }

    public func save(_ snapshot: MailboxSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: [.atomic])
    }
}
