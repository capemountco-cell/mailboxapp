import Foundation

/// Rules and sender choices (Always in Inbox, Always in Noise, Blocked…) shared between your iPhone and Mac
/// through your own email account: one small message in a "Mailbox Settings" folder there. No server of ours
/// is involved; whichever device changed something last wins.
public struct SyncedSettings: Codable, Equatable, Sendable {
    public var version = 1
    public var updatedAt: Date
    public var rules: [MailRule]
    public var senderLists: SenderLists
    /// The email accounts added on any device (no passwords or codes: those never leave a device),
    /// so the other device can offer to add them too. Missing in settings saved by older versions.
    public var accounts: [MailAccount]?

    public init(updatedAt: Date, rules: [MailRule], senderLists: SenderLists, accounts: [MailAccount]? = nil) {
        self.updatedAt = updatedAt
        self.rules = rules
        self.senderLists = senderLists
        self.accounts = accounts
    }

    static let marker = "MAILBOX-SETTINGS:"
    static let endMarker = "END-MAILBOX-SETTINGS"

    /// The message body: a short note for anyone who opens it, then the settings.
    public func messageBody() -> String {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let data = (try? enc.encode(self)) ?? Data()
        let b64 = data.base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed])
        return "Mailbox keeps your rules, sender choices and list of accounts (never passwords) here so your iPhone and Mac stay in step. Please leave this message where it is.\n\n\(Self.marker)\n\(b64)\n\(Self.endMarker)\n"
    }

    public static func from(body text: String) -> SyncedSettings? {
        guard let r = text.range(of: marker) else { return nil }
        let rest = text[r.upperBound...]
        let block = rest.range(of: endMarker).map { rest[..<$0.lowerBound] } ?? rest
        let b64 = block.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "/" || $0 == "=") }
        guard let data = Data(base64Encoded: String(b64)) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(SyncedSettings.self, from: data)
    }
}

extension MailEngine {
    public static let settingsMailbox = "Mailbox Settings"

    /// Saves the settings as the one message in "Mailbox Settings" (created the first time), removing older copies.
    public func pushSettings(_ s: SyncedSettings, account: MailAccount, password: String) async throws {
        let me = EmailAddress(name: "Mailbox", address: account.email)
        let msg = OutgoingMessage(from: me, to: [me], cc: [], subject: "Mailbox settings (please keep)", body: s.messageBody())
        let built = MessageComposer.build(msg, date: s.updatedAt)
        try await session(account, password: password) { client in
            try? await client.createMailbox(Self.settingsMailbox)
            let newUID = try await client.append(built.data, to: Self.settingsMailbox, flags: ["\\Seen"])
            _ = try await client.select(Self.settingsMailbox)
            let all = try await client.uidSearch("ALL")
            let old = all.filter { $0 != newUID && (newUID == nil || $0 < newUID!) }
            if !old.isEmpty { try? await client.remove(uids: old) }
        }
    }

    /// The newest saved settings, or nil when there are none yet.
    public func pullSettings(account: MailAccount, password: String) async throws -> SyncedSettings? {
        try await session(account, password: password) { client in
            guard (try? await client.select(Self.settingsMailbox, readOnly: true)) != nil else { return nil }
            let uids = try await client.uidSearch("ALL")
            var best: SyncedSettings?
            for uid in uids.sorted(by: >).prefix(3) {
                guard let raw = try await client.fetchFull(uid: uid) else { continue }
                let text = MIMEParser.extractBody(from: Charset.decode(raw, charset: "utf-8")).plainText
                if let s = SyncedSettings.from(body: text), s.updatedAt > (best?.updatedAt ?? .distantPast) { best = s }
            }
            return best
        }
    }
}
