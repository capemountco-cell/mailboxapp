import Foundation

public typealias TransportFactory = @Sendable (ServerSettings) -> MailTransport

public struct SyncResult: Sendable {
    public var messages: [MailMessage]
    /// UIDs that were present before but are gone from the server now.
    public var removedIDs: Set<String>
}

/// Stateless helpers that open a connection, do one job and log out.
public struct MailEngine: Sendable {
    public let makeTransport: TransportFactory

    public init(makeTransport: @escaping TransportFactory) {
        self.makeTransport = makeTransport
    }

    #if canImport(Darwin)
    public static let live = MailEngine { settings in
        StreamTaskTransport(host: settings.host, port: settings.port, useTLS: settings.security == .tls)
    }
    #endif

    private func session<T>(_ account: MailAccount, password: String, _ body: (IMAPClient) async throws -> T) async throws -> T {
        let client = IMAPClient(transport: makeTransport(account.imap))
        do {
            try await client.connect()
            try await client.login(username: account.username, password: password)
            let result = try await body(client)
            await client.logout()
            return result
        } catch {
            await client.logout()
            throw error
        }
    }

    /// Signs in and discovers the special folders. Used when adding an account.
    public func verify(_ account: MailAccount, password: String) async throws -> MailboxRoles {
        try await session(account, password: password) { client in
            let boxes = try await client.listMailboxes()
            return MailboxRoles.resolve(boxes, provider: account.provider)
        }
    }

    /// Downloads recent messages from one folder. `known` holds UIDs already cached for that folder.
    public func sync(
        _ account: MailAccount, password: String, roles: MailboxRoles, folder: MailFolder,
        known: [UInt32: MailMessage], filter: SpamFilter, days: Int = 30, limit: Int = 150, now: Date = Date()
    ) async throws -> SyncResult {
        guard let box = roles.serverName(for: folder) else { return SyncResult(messages: [], removedIDs: []) }
        return try await session(account, password: password) { client in
            try await client.select(box)
            let since = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
            var uids = try await client.uidSearch("SINCE \(IMAPParse.searchDate(since))")
            uids.sort()
            if uids.count > limit { uids = Array(uids.suffix(limit)) }
            let present = Set(uids)
            let newUIDs = uids.filter { known[$0] == nil }
            var out: [MailMessage] = []
            // Fetch in chunks to keep responses small.
            for chunk in stride(from: 0, to: newUIDs.count, by: 40).map({ Array(newUIDs[$0..<min($0 + 40, newUIDs.count)]) }) {
                let fetched = try await client.fetchSummaries(uids: chunk)
                out += fetched.map { MessageBuilder.build(fetched: $0, account: account, serverMailbox: box, folder: folder, filter: filter) }
            }
            // Refresh read/flag state for messages we already have.
            let existing = uids.filter { known[$0] != nil }
            if !existing.isEmpty {
                for f in try await client.fetchFlags(uids: existing) {
                    guard var m = known[f.uid] else { continue }
                    m.isRead = f.isSeen
                    m.isFlagged = f.isFlagged
                    out.append(m)
                }
            }
            let removed = Set(known.filter { !present.contains($0.key) && $0.value.date >= since }.map(\.value.id))
            return SyncResult(messages: out, removedIDs: removed)
        }
    }

    /// Moves a message to the server folder for `folder`.
    /// Returns the message's new location (mailbox, uid) when known.
    @discardableResult
    public func move(_ message: MailMessage, to folder: MailFolder, account: MailAccount, password: String, roles: MailboxRoles) async throws -> (mailbox: String, uid: UInt32?)? {
        guard let dest = roles.serverName(for: folder), dest != message.serverMailbox else { return nil }
        return try await session(account, password: password) { client in
            try await client.select(message.serverMailbox)
            // Gmail: taking a message out of All Mail deletes it, so copy (= add the label) instead.
            if account.provider == .gmail, message.serverMailbox == roles.archive {
                let map = try await client.copy(uids: [message.uid], to: dest)
                return (dest, map[message.uid])
            }
            // On Gmail, moving to All Mail simply removes the Inbox label.
            let map = try await client.move(uids: [message.uid], to: dest)
            return (dest, map[message.uid])
        }
    }

    public func setFlag(_ flag: String, on: Bool, message: MailMessage, account: MailAccount, password: String) async throws {
        try await session(account, password: password) { client in
            try await client.select(message.serverMailbox)
            try await client.setFlags([flag], uids: [message.uid], add: on)
        }
    }

    public func body(of message: MailMessage, account: MailAccount, password: String) async throws -> MessageBody {
        try await session(account, password: password) { client in
            try await client.select(message.serverMailbox, readOnly: true)
            guard let raw = try await client.fetchFull(uid: message.uid) else {
                return MessageBody(plainText: message.snippet)
            }
            let text = Charset.decode(raw, charset: "utf-8")
            return MIMEParser.extractBody(from: text)
        }
    }

    public func send(_ outgoing: OutgoingMessage, account: MailAccount, password: String, roles: MailboxRoles) async throws {
        let built = MessageComposer.build(outgoing)
        let smtp = SMTPClient(transport: makeTransport(account.smtp), security: account.smtp.security,
                              heloName: account.email.split(separator: "@").last.map(String.init) ?? "mailbox.local")
        try await smtp.send(outgoing, built: built, username: account.username, password: password)
        // Gmail files sent mail automatically; others need a copy appended.
        if account.provider != .gmail, let sent = roles.sent {
            try? await session(account, password: password) { client in
                try await client.append(built.data, to: sent)
            }
        }
    }
}
