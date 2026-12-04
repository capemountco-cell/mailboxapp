import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias TransportFactory = @Sendable (ServerSettings) -> MailTransport

public struct SyncResult: Sendable {
    public var messages: [MailMessage]
    /// UIDs that were present before but are gone from the server now.
    public var removedIDs: Set<String>
    /// The folder's UIDVALIDITY now (0 if the server didn't say). Pass it back as `knownValidity` next time.
    public var uidValidity: UInt32 = 0
    /// Ids of cached emails whose numbers no longer mean anything because the server renumbered the
    /// folder (UIDVALIDITY changed). Also listed in `removedIDs`.
    public var renumberedIDs: Set<String> = []
}

/// Stateless helpers that open a connection, do one job and log out.
public struct MailEngine: Sendable {
    public let makeTransport: TransportFactory
    /// The long-lived connection that waits for new mail (IDLE) needs a read timeout longer than the wait.
    public let makeWatchTransport: TransportFactory?

    public init(makeTransport: @escaping TransportFactory, makeWatchTransport: TransportFactory? = nil) {
        self.makeTransport = makeTransport
        self.makeWatchTransport = makeWatchTransport
    }

    #if canImport(Darwin)
    public static let live = MailEngine(makeTransport: { settings in
        StreamTaskTransport(host: settings.host, port: settings.port, useTLS: settings.security == .tls)
    }, makeWatchTransport: { settings in
        StreamTaskTransport(host: settings.host, port: settings.port, useTLS: settings.security == .tls, timeout: 20 * 60)
    })
    #endif

    func session<T>(_ account: MailAccount, password: String, _ body: (IMAPClient) async throws -> T) async throws -> T {
        let client = IMAPClient(transport: makeTransport(account.imap))
        do {
            try await client.connect()
            try await client.login(username: account.username, password: password)
            let result = try await body(client)
            await client.logout()
            return result
        } catch {
            // The connection may be dead (a timeout, a dropped line): a LOGOUT would then wait the whole read
            // timeout again before the error reaches the app, holding up the next check for mail. Just close it.
            await client.disconnect()
            throw error
        }
    }

    /// Keeps a connection open on the Inbox and returns when new mail lands there (true), or when `maxWait`
    /// passes with nothing new (false). Returns nil when the server can't do this (no IDLE): check on a timer.
    public func waitForNewMail(_ account: MailAccount, password: String, inbox: String = "INBOX",
                               maxWait: TimeInterval) async throws -> Bool? {
        let transport = (makeWatchTransport ?? makeTransport)(account.imap)
        let client = IMAPClient(transport: transport)
        // Cancelled (the iPhone app put away, the account removed): close the connection, which ends a wait
        // that is blocked on the network at once instead of leaving it open until the server speaks.
        return try await withTaskCancellationHandler {
            do {
                try Task.checkCancellation()
                try await client.connect()
                try await client.login(username: account.username, password: password)
                // Some servers list everything they can do only after signing in.
                if await !client.capabilities.contains("IDLE") { try await client.run("CAPABILITY") }
                guard await client.capabilities.contains("IDLE") else { await client.logout(); return nil }
                let info = try await client.select(inbox, readOnly: true)
                try Task.checkCancellation()
                let arrived = try await client.idle(maxWait: maxWait, exists: info.exists)
                await client.logout()
                return arrived
            } catch {
                // The connection may be dead: a LOGOUT would wait for an answer up to the long read timeout.
                await client.disconnect()
                throw error
            }
        } onCancel: {
            transport.close()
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
    /// `knownValidity` is the folder's UIDVALIDITY when `known` was downloaded: if the server has renumbered
    /// the folder since, the old numbers point at different emails, so everything is downloaded afresh.
    public func sync(
        _ account: MailAccount, password: String, roles: MailboxRoles, folder: MailFolder,
        known knownIn: [UInt32: MailMessage], filter: SpamFilter, days: Int = 30, limit: Int = 150, now: Date = Date(),
        knownValidity: UInt32? = nil, wholeFolder: Bool = false, depth: Int = 1500
    ) async throws -> SyncResult {
        guard let box = roles.serverName(for: folder) else { return SyncResult(messages: [], removedIDs: []) }
        return try await session(account, password: password) { client in
            let info = try await client.select(box)
            var known = knownIn
            var renumbered: Set<String> = []
            if let old = knownValidity, old != 0, info.uidValidity != 0, old != info.uidValidity {
                renumbered = Set(knownIn.values.map(\.id))
                known = [:]
            }
            let since = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
            // The Inbox shows everything still in it, however old (like Gmail and Apple Mail): every email
            // in the folder is listed, the newest `depth` are kept in the app, and up to `limit` not yet
            // downloaded come down per check, newest first, so a big inbox fills in over a few checks.
            // Other folders keep to the last `days`.
            var uids = try await client.uidSearch(wholeFolder ? "ALL" : "SINCE \(IMAPParse.searchDate(since))")
            uids.sort()
            // Everything still on the server counts as present, even past the download limit:
            // otherwise older emails in a busy inbox would vanish from the app on every check.
            let present = Set(uids)
            let newUIDs: [UInt32]
            if wholeFolder {
                if uids.count > depth { uids = Array(uids.suffix(depth)) }
                newUIDs = Array(uids.filter { known[$0] == nil }.suffix(limit))
            } else {
                if uids.count > limit { uids = Array(uids.suffix(limit)) }
                newUIDs = uids.filter { known[$0] == nil }
            }
            var out: [MailMessage] = []
            // Fetch in chunks to keep responses small.
            for chunk in stride(from: 0, to: newUIDs.count, by: 40).map({ Array(newUIDs[$0..<min($0 + 40, newUIDs.count)]) }) {
                let fetched = try await Self.fetchAll(chunk, client: client)
                out += fetched.map { f in
                    var m = MessageBuilder.build(fetched: f, account: account, serverMailbox: box, folder: folder, filter: filter)
                    // Older mail you've kept in your Inbox stays there as you left it: it isn't re-sorted into
                    // Noise (and filed away on the server) just because it is downloaded for the first time.
                    if wholeFolder, m.date < since {
                        if [.noise, .newsletters].contains(m.folder) { m.folder = .inbox }
                        m.newSender = nil
                    }
                    return m
                }
            }
            // Refresh read/flag state for messages we already have.
            // (Read and starred state for the newest few hundred; older ones rarely change.)
            let existing = Array(uids.filter { known[$0] != nil }.suffix(wholeFolder ? 400 : limit))
            if !existing.isEmpty {
                for f in try await client.fetchFlags(uids: existing) {
                    guard var m = known[f.uid] else { continue }
                    m.isRead = f.isSeen
                    m.isFlagged = f.isFlagged
                    out.append(m)
                }
            }
            let removed = Set(known.filter { !present.contains($0.key) && (wholeFolder || $0.value.date >= since) }.map(\.value.id))
            return SyncResult(messages: out, removedIDs: removed.union(renumbered), uidValidity: info.uidValidity,
                              renumberedIDs: renumbered)
        }
    }

    /// Fetches every email in `uids`, so one the server can't read (or we can't parse) never hides the others.
    /// Anything the batch left out is tried on its own, then with headers only.
    static func fetchAll(_ uids: [UInt32], client: IMAPClient) async throws -> [FetchedMessage] {
        var got: [FetchedMessage] = []
        do {
            got = try await client.fetchSummaries(uids: uids)
        } catch MailError.commandFailed {
            // A refusal of the whole batch: fall through and try each email on its own.
        }
        var have = Set(got.map(\.uid))
        got = got.filter { uids.contains($0.uid) }
        let missing = uids.filter { !have.contains($0) }
        guard !missing.isEmpty else { return got }
        for uid in missing {
            if uids.count > 1, let one = try? await client.fetchSummaries(uids: [uid]).first(where: { $0.uid == uid }) {
                got.append(one); have.insert(uid); continue
            }
            if let light = try? await client.fetchHeaders(uids: [uid]).first(where: { $0.uid == uid }) {
                got.append(light); have.insert(uid)
            }
        }
        return got
    }

    /// Moves a message to the server folder for `folder`.
    /// Returns the message's new location (mailbox, uid) when known.
    @discardableResult
    public func move(_ message: MailMessage, to folder: MailFolder, account: MailAccount, password: String, roles: MailboxRoles) async throws -> (mailbox: String, uid: UInt32?)? {
        guard let dest = roles.serverName(for: folder), dest != message.serverMailbox, message.uid != 0 else { return nil }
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

    /// Moves several messages in one connection. Returns each message id's new location.
    @discardableResult
    public func moveMany(_ messages: [MailMessage], to folder: MailFolder, account: MailAccount, password: String,
                         roles: MailboxRoles) async throws -> [String: (mailbox: String, uid: UInt32?)] {
        guard let dest = roles.serverName(for: folder) else { return [:] }
        // An email whose server number isn't known yet (0) is left out, so it can't spoil the whole batch.
        let groups = Dictionary(grouping: messages.filter { $0.serverMailbox != dest && $0.uid != 0 }, by: \.serverMailbox)
        guard !groups.isEmpty else { return [:] }
        return try await session(account, password: password) { client in
            var out: [String: (mailbox: String, uid: UInt32?)] = [:]
            for (box, items) in groups {
                try await client.select(box)
                let uids = items.map(\.uid)
                let map: [UInt32: UInt32]
                if account.provider == .gmail, box == roles.archive {
                    map = try await client.copy(uids: uids, to: dest)
                } else {
                    map = try await client.move(uids: uids, to: dest)
                }
                for m in items { out[m.id] = (dest, map[m.uid]) }
            }
            return out
        }
    }

    /// Makes sure the server has a "Noise" folder (a label on Gmail) and returns updated roles.
    public func ensureNoiseFolder(_ account: MailAccount, password: String, roles: MailboxRoles) async throws -> MailboxRoles {
        if roles.noise != nil { return roles }
        return try await session(account, password: password) { client in
            var updated = roles
            let existing = try await client.listMailboxes()
            if let found = MailboxRoles.resolve(existing, provider: account.provider).noise {
                updated.noise = found
                return updated
            }
            try? await client.createMailbox(MailboxRoles.noiseFolderName)
            let after = try await client.listMailboxes()
            updated.noise = MailboxRoles.resolve(after, provider: account.provider).noise ?? MailboxRoles.noiseFolderName
            return updated
        }
    }

    public enum UnsubscribeOutcome: Equatable, Sendable {
        /// Done in the background (one-click or email).
        case done
        /// The sender needs you to confirm on their web page.
        case openPage(URL)
        case unavailable
    }

    /// Unsubscribes the safest way the sender allows: one-click POST, then an email, then their web page.
    public func unsubscribe(_ info: UnsubscribeInfo, account: MailAccount, password: String, roles: MailboxRoles,
                            post: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil) async -> UnsubscribeOutcome {
        if info.oneClick, let url = info.web, url.scheme?.lowercased() == "https" {
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("List-Unsubscribe=One-Click".utf8)
            let send = post ?? { try await URLSession.shared.data(for: $0) }
            if let (_, response) = try? await send(request), let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return .done
            }
        }
        if let mailto = info.mailto, !mailto.isEmpty {
            let parts = mailto.split(separator: "?", maxSplits: 1)
            let address = String(parts[0]).removingPercentEncoding ?? String(parts[0])
            var subject = "unsubscribe"
            if parts.count > 1 {
                for pair in parts[1].split(separator: "&") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    if kv.count == 2, kv[0].lowercased() == "subject" {
                        subject = String(kv[1]).removingPercentEncoding ?? subject
                    }
                }
            }
            let message = OutgoingMessage(from: EmailAddress(address: account.email), to: [EmailAddress(address: address)],
                                          subject: subject, body: "Please unsubscribe me from this list.")
            if (try? await send(message, account: account, password: password, roles: MailboxRoles())) != nil {
                return .done
            }
        }
        if let web = info.web { return .openPage(web) }
        return .unavailable
    }

    /// Searches mail beyond what's on the device, using the provider's own search
    /// (Gmail's search language on Gmail). Runs from the device straight to the provider.
    public func searchProvider(_ q: SearchQuery, account: MailAccount, password: String, roles: MailboxRoles,
                               filter: SpamFilter, knownIDs: Set<String>, limit: Int = 40) async throws -> [MailMessage] {
        try await session(account, password: password) { client in
            let caps = await client.capabilities
            let gmail = account.provider == .gmail || caps.contains("X-GM-EXT-1")
            var boxes: [(String, MailFolder)] = []
            if gmail, let all = roles.archive { boxes = [(all, .archive)] }
            else {
                boxes = [(roles.inbox, .inbox)]
                if let a = roles.archive { boxes.append((a, .archive)) }
            }
            var out: [MailMessage] = []
            for (box, folder) in boxes {
                try await client.select(box, readOnly: true)
                let criteria = gmail
                    ? "X-GM-RAW \(IMAPParse.quote(ProviderSearch.ascii(ProviderSearch.gmailQuery(q))))"
                    : ProviderSearch.imapCriteria(q)
                var uids = try await client.search(criteria)
                uids.sort()
                let wanted = uids.suffix(limit).filter { !knownIDs.contains("\(account.id)|\(box)|\($0)") }
                guard !wanted.isEmpty else { continue }
                let fetched = try await client.fetchSummaries(uids: Array(wanted))
                out += fetched.map {
                    var m = MessageBuilder.build(fetched: $0, account: account, serverMailbox: box, folder: folder, filter: filter)
                    if m.folder == .inbox && folder == .archive { m.folder = .archive }
                    return m
                }
            }
            return out.sorted { $0.date > $1.date }
        }
    }

    /// Downloads one attachment's bytes (only that file, not the whole email). If the file's part number
    /// isn't known or the server returns nothing for it, falls back to the whole email and takes the file from it.
    public func download(_ attachment: AttachmentInfo, of message: MailMessage, account: MailAccount, password: String) async throws -> Data {
        try await session(account, password: password) { client in
            try await client.select(message.serverMailbox, readOnly: true)
            if let section = attachment.section,
               let raw = try? await client.fetchPart(uid: message.uid, section: section), !raw.isEmpty {
                let data = BodyStructure.decode(raw, encoding: attachment.encoding)
                if !data.isEmpty { return data }
            }
            guard let full = try await client.fetchFull(uid: message.uid),
                  let data = MIMEParser.attachmentData(attachment, in: Charset.decode(full, charset: "utf-8")),
                  !data.isEmpty else {
                throw MailError.protocolError("The file wasn't found on the server.")
            }
            return data
        }
    }

    /// Copies a draft into the account's Drafts folder (replacing the previous copy), so it shows up
    /// on every device and in webmail. Returns the folder and the new copy's UID.
    public func saveDraftToServer(_ draft: Draft, account: MailAccount, password: String, roles: MailboxRoles,
                                  now: Date = Date()) async throws -> (mailbox: String, uid: UInt32?) {
        guard let box = roles.drafts ?? draft.serverMailbox else { throw MailError.commandFailed("No Drafts folder") }
        let outgoing = OutgoingMessage(
            from: EmailAddress(name: account.displayName == account.email ? "" : account.displayName, address: account.email),
            to: AddressParser.parseList(draft.to), cc: AddressParser.parseList(draft.cc),
            subject: draft.subject, body: draft.body, inReplyTo: draft.inReplyTo, references: draft.references,
            html: draft.html)
        let built = MessageComposer.build(outgoing, date: now, messageID: "<draft-\(draft.id.uuidString.lowercased())@mailbox.local>")
        return try await session(account, password: password) { client in
            let newUID = try await client.append(built.data, to: box, flags: ["\\Draft", "\\Seen"])
            if let old = draft.serverUID, draft.serverMailbox == box, old != newUID {
                try await client.select(box)
                try? await client.remove(uids: [old])
            }
            return (box, newUID)
        }
    }

    /// Deletes the server copy of a draft (after it's sent or discarded).
    public func deleteDraftFromServer(_ draft: Draft, account: MailAccount, password: String) async throws {
        guard let box = draft.serverMailbox, let uid = draft.serverUID else { return }
        try await session(account, password: password) { client in
            try await client.select(box)
            try await client.remove(uids: [uid])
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

    /// Returns false when the email went out but its copy couldn't be put in the Sent folder.
    @discardableResult
    public func send(_ outgoing: OutgoingMessage, account: MailAccount, password: String, roles: MailboxRoles) async throws -> Bool {
        let built = MessageComposer.build(outgoing)
        let smtp = SMTPClient(transport: makeTransport(account.smtp), security: account.smtp.security,
                              heloName: account.email.split(separator: "@").last.map(String.init) ?? "mailbox.local")
        try await smtp.send(outgoing, built: built, username: account.username, password: password)
        // Gmail files sent mail automatically; others need a copy appended.
        guard account.provider != .gmail, let sent = roles.sent else { return true }
        for attempt in 0..<2 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 2_000_000_000) }
            if (try? await session(account, password: password, { client in
                if attempt > 0 {
                    // The first try may have been saved even though its answer was lost on the way back:
                    // look for it before saving another copy, so Sent doesn't show the email twice.
                    try await client.select(sent, readOnly: true)
                    if try await !client.search("HEADER Message-ID \"\(built.messageID)\"").isEmpty { return }
                }
                try await client.append(built.data, to: sent)
            })) != nil { return true }
        }
        return false
    }
}
