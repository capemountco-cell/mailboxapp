import Foundation

public enum Categorizer {
    static let receiptWords = ["receipt", "your order", "order confirmation", "order #", "invoice", "has shipped", "shipped",
                               "out for delivery", "delivered", "payment received", "payment confirmation", "your statement",
                               "statement is ready", "your bill", "booking confirmation", "reservation confirmed",
                               "itinerary", "e-ticket", "purchase", "subscription renewed", "refund"]
    static let bulkLocalParts = ["noreply", "no-reply", "donotreply", "do-not-reply", "newsletter", "news", "marketing",
                                 "hello", "info", "updates", "digest", "mailer", "notifications", "notification", "promo", "offers", "deals"]
    static let personalSignals = ["?", "can you", "could you", "please", "let me know", "meeting", "call", "tomorrow",
                                  "today", "asap", "urgent", "deadline", "when are you", "are you free"]

    public static func isBulk(headers: MailHeaders, from: EmailAddress) -> Bool {
        if headers["list-unsubscribe"] != nil || headers["list-id"] != nil { return true }
        let precedence = (headers["precedence"] ?? "").lowercased()
        if precedence.contains("bulk") || precedence.contains("list") || precedence.contains("junk") { return true }
        if headers["x-campaign"] != nil || headers["x-mailchimp-campaign"] != nil || headers["feedback-id"] != nil { return true }
        let local = from.address.split(separator: "@").first.map { $0.lowercased() } ?? ""
        return bulkLocalParts.contains { local == $0 || local.hasPrefix($0 + "+") || local.hasPrefix($0 + ".") }
    }

    public static func categorize(
        from: EmailAddress, subject: String, snippet: String, headers: MailHeaders,
        spam: SpamVerdict, isKnownContact: Bool, isFlagged: Bool, toMe: Bool
    ) -> MailCategory {
        if spam.isSpam { return .spam }
        if isFlagged || isKnownContact { return .important }
        let text = (subject + " " + snippet).lowercased()
        let bulk = isBulk(headers: headers, from: from)
        if receiptWords.contains(where: { text.contains($0) }) { return .receipt }
        if bulk { return .newsletter }
        if toMe && personalSignals.contains(where: { text.contains($0) }) { return .important }
        return .everyday
    }
}

/// Turns raw IMAP results into app messages.
public enum MessageBuilder {
    public static func build(
        fetched: FetchedMessage, account: MailAccount, serverMailbox: String, folder: MailFolder,
        filter: SpamFilter
    ) -> MailMessage {
        let headerText = String(decoding: fetched.header ?? Data(), as: UTF8.self)
        let headers = MailHeaders(parsing: headerText)
        let from = AddressParser.parseList(headers["from"]).first ?? EmailAddress(address: "unknown@unknown")
        let replyTo = AddressParser.parseList(headers["reply-to"]).first
        let to = AddressParser.parseList(headers["to"])
        let cc = AddressParser.parseList(headers["cc"])
        let subject = headers.decoded("subject").map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let partial = Charset.decode(fetched.partialText ?? Data(), charset: "utf-8")
        let snippet = MIMEParser.snippet(headers: headers, partialBody: partial)
        let date = MailDate.parse(headers["date"]) ?? fetched.internalDate ?? Date()
        let messageID = headers["message-id"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let refs = (headers["references"] ?? "").split(separator: " ").map(String.init).filter { $0.hasPrefix("<") }
        let contentType = HeaderValue(headers["content-type"] ?? "text/plain")
        let hasAttachments = contentType.value == "multipart/mixed"
        let me = account.email.lowercased()
        let toMe = (to + cc).contains { $0.address.lowercased() == me }

        let verdict: SpamVerdict
        if folder == .sent {
            verdict = SpamVerdict(score: 0, reasons: [])
        } else {
            verdict = filter.evaluate(SpamInput(from: from, replyTo: replyTo, subject: subject, body: snippet, headers: headers))
        }
        let known = filter.lists.contacts.contains(from.address.lowercased())
        var category = Categorizer.categorize(from: from, subject: subject, snippet: snippet, headers: headers,
                                              spam: verdict, isKnownContact: known, isFlagged: fetched.isFlagged, toMe: toMe)
        var resolvedFolder = folder
        if folder == .spam { category = .spam }
        if folder == .inbox && verdict.isSpam { resolvedFolder = .spam }

        return MailMessage(
            id: "\(account.id)|\(serverMailbox)|\(fetched.uid)",
            accountID: account.id, uid: fetched.uid, serverMailbox: serverMailbox, messageID: messageID,
            from: from, replyTo: replyTo, to: to, cc: cc, subject: subject.isEmpty ? "(No subject)" : subject,
            date: date, snippet: snippet, isRead: fetched.isSeen, isFlagged: fetched.isFlagged,
            folder: resolvedFolder, category: category, spamScore: verdict.score, references: refs,
            hasAttachments: hasAttachments, isBulk: Categorizer.isBulk(headers: headers, from: from),
            spamReasons: verdict.reasons
        )
    }
}

/// Which real server folder plays each role.
public struct MailboxRoles: Codable, Sendable, Equatable {
    public var inbox = "INBOX"
    public var archive: String?
    public var spam: String?
    public var trash: String?
    public var sent: String?

    public init() {}

    public static func resolve(_ boxes: [IMAPMailbox], provider: MailProvider) -> MailboxRoles {
        var roles = MailboxRoles()
        func find(_ attr: String, names: [String]) -> String? {
            if let m = boxes.first(where: { $0.has(attr) }) { return m.name }
            for n in names {
                if let m = boxes.first(where: { $0.displayName.caseInsensitiveCompare(n) == .orderedSame }) { return m.name }
            }
            return nil
        }
        if provider == .gmail {
            roles.archive = find("\\All", names: ["[Gmail]/All Mail", "[Google Mail]/All Mail"])
        } else {
            roles.archive = find("\\Archive", names: ["Archive", "Archives", "INBOX.Archive", "Archived"])
        }
        roles.spam = find("\\Junk", names: ["[Gmail]/Spam", "Junk", "Spam", "Bulk Mail", "Bulk", "INBOX.Junk", "Junk E-mail"])
        roles.trash = find("\\Trash", names: ["[Gmail]/Trash", "Trash", "Deleted Messages", "Deleted Items", "INBOX.Trash", "Bin"])
        roles.sent = find("\\Sent", names: ["[Gmail]/Sent Mail", "Sent", "Sent Messages", "Sent Items", "INBOX.Sent"])
        return roles
    }

    public func serverName(for folder: MailFolder) -> String? {
        switch folder {
        case .inbox, .later: return inbox
        case .archive: return archive
        case .spam: return spam
        case .trash: return trash
        case .sent: return sent
        }
    }
}

// MARK: - Snooze

public enum SnoozeOption: String, CaseIterable, Sendable, Identifiable {
    case laterToday, thisEvening, tomorrow, thisWeekend, nextWeek, inAMonth, someday

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .laterToday: return "Later Today"
        case .thisEvening: return "This Evening"
        case .tomorrow: return "Tomorrow"
        case .thisWeekend: return "This Weekend"
        case .nextWeek: return "Next Week"
        case .inAMonth: return "In a Month"
        case .someday: return "Someday"
        }
    }

    public var symbol: String {
        switch self {
        case .laterToday: return "cup.and.saucer.fill"
        case .thisEvening: return "moon.stars.fill"
        case .tomorrow: return "sunrise.fill"
        case .thisWeekend: return "sofa.fill"
        case .nextWeek: return "briefcase.fill"
        case .inAMonth: return "calendar"
        case .someday: return "sparkles"
        }
    }

    /// When the message comes back.
    public func wakeDate(from now: Date, calendar: Calendar = .current) -> Date {
        func at(_ day: Date, hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }
        switch self {
        case .laterToday:
            return calendar.date(byAdding: .hour, value: 3, to: now) ?? now
        case .thisEvening:
            let evening = at(now, hour: 18)
            if evening > now.addingTimeInterval(30 * 60) { return evening }
            return at(calendar.date(byAdding: .day, value: 1, to: now) ?? now, hour: 18)
        case .tomorrow:
            return at(calendar.date(byAdding: .day, value: 1, to: now) ?? now, hour: 8)
        case .thisWeekend:
            // Next Saturday 9am (or next week's if it's already the weekend).
            var comps = DateComponents()
            comps.weekday = 7
            comps.hour = 9
            return calendar.nextDate(after: now, matching: comps, matchingPolicy: .nextTime) ?? now
        case .nextWeek:
            var comps = DateComponents()
            comps.weekday = 2
            comps.hour = 8
            return calendar.nextDate(after: now, matching: comps, matchingPolicy: .nextTime) ?? now
        case .inAMonth:
            return at(calendar.date(byAdding: .month, value: 1, to: now) ?? now, hour: 8)
        case .someday:
            return at(calendar.date(byAdding: .month, value: 3, to: now) ?? now, hour: 8)
        }
    }
}

// MARK: - Inbox summary (menu bar + widgets)

public struct InboxSummary: Sendable, Equatable {
    public var unread: Int
    public var important: Int
    public var everyday: Int
    public var newsletters: Int
    public var receipts: Int
    public var spamCaughtToday: Int
    public var snoozed: Int
    public var nextWake: Date?
    public var topImportant: [MailMessage]

    public static func make(from messages: [MailMessage], now: Date = Date(), calendar: Calendar = .current) -> InboxSummary {
        let inbox = messages.filter { $0.folder == .inbox }
        let unreadInbox = inbox.filter { !$0.isRead }
        let startOfDay = calendar.startOfDay(for: now)
        let snoozed = messages.filter { $0.folder == .later }
        return InboxSummary(
            unread: unreadInbox.count,
            important: unreadInbox.filter { $0.category == .important }.count,
            everyday: unreadInbox.filter { $0.category == .everyday }.count,
            newsletters: unreadInbox.filter { $0.category == .newsletter }.count,
            receipts: unreadInbox.filter { $0.category == .receipt }.count,
            spamCaughtToday: messages.filter { $0.folder == .spam && $0.date >= startOfDay }.count,
            snoozed: snoozed.count,
            nextWake: snoozed.compactMap(\.snoozedUntil).min(),
            topImportant: Array(inbox.filter { $0.category == .important }.sorted { $0.date > $1.date }.prefix(5))
        )
    }

    /// Short line for the menu bar.
    public var headline: String {
        if important > 0 { return important == 1 ? "1 important email" : "\(important) important emails" }
        if unread > 0 { return unread == 1 ? "1 new email" : "\(unread) new emails" }
        return "Inbox zero"
    }
}

/// Wakes snoozed messages whose time has come.
public enum SnoozeEngine {
    public static func wake(_ messages: inout [MailMessage], now: Date = Date()) -> [MailMessage] {
        var woken: [MailMessage] = []
        for i in messages.indices where messages[i].folder == .later {
            if let until = messages[i].snoozedUntil, until <= now {
                messages[i].folder = .inbox
                messages[i].snoozedUntil = nil
                messages[i].isRead = false
                woken.append(messages[i])
            }
        }
        return woken
    }
}
