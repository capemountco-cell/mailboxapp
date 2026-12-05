import Foundation

public enum Categorizer {
    /// Mail that must never be buried: money, security and account access.
    static let alertPhrases = [
        "transaction declined", "card declined", "payment declined", "payment failed", "payment was declined",
        "declined due to", "unable to process your payment", "insufficient funds", "overdraft", "low balance",
        "fraud alert", "possible fraud", "fraudulent", "suspicious activity", "unusual activity", "security alert", "new sign-in", "new login",
        "sign-in attempt", "verification code", "security code", "one-time code", "one time code", "passcode",
        "password reset", "reset your password", "password was changed", "two-factor", "2fa",
        "direct deposit", "deposit received", "wire transfer", "transfer received", "payment received",
        "you sent", "you received", "money was sent", "invoice is due", "payment is due", "bill is due",
        "past due", "autopay", "your card", "card ending", "account ending", "statement is ready",
    ]

    /// Useful, but only when it isn't a newsletter talking about the topic.
    static let personalAlertPhrases = [
        "tax document", "1099", "w-2", "boarding pass", "flight cancelled", "flight canceled", "gate change",
        "check-in is open", "interview", "offer letter", "appointment confirmed", "prescription",
    ]

    /// Words that mean "marketing", which cancels an alert match ("Card offer: 80% off").
    static let promoWords = ["% off", "sale", "deal", "deals", "shop ", "free gift", "coupon", "promo", "save up to",
                             "limited time", "black friday", "cyber monday", "exclusive offer", "new arrivals", "discount",
                             "rewards points", "win ", "sweepstakes", "jobs near you", "matches are waiting"]

    static let receiptWords = ["receipt", "your order", "order confirmation", "order #", "has shipped", "shipped",
                               "out for delivery", "delivered", "booking confirmation", "reservation confirmed",
                               "itinerary", "e-ticket", "subscription renewed", "refund", "thanks for your purchase"]

    static let bulkLocalParts = ["noreply", "no-reply", "donotreply", "do-not-reply", "newsletter", "news", "marketing",
                                 "hello", "info", "updates", "digest", "mailer", "notifications", "notification", "promo",
                                 "offers", "deals", "team", "community", "editors", "daily", "weekly", "contact", "support"]

    static let personalSignals = ["?", "can you", "could you", "please", "let me know", "meeting", "call", "tomorrow",
                                  "today", "asap", "urgent", "deadline", "when are you", "are you free"]

    static let bulkHeaders = ["list-unsubscribe", "list-id", "x-campaign", "x-mailchimp-campaign", "feedback-id",
                              "x-sg-eid", "x-mailgun-tag", "x-ses-outgoing", "x-mc-user", "x-campaignid", "x-marketoid",
                              "x-sfmc-stack", "x-klaviyo", "x-beehiiv-type", "x-substack", "x-convertkit"]

    /// Addresses that only ever send automated mail, whatever else the email looks like.
    static let automatedOnlyLocalParts = ["noreply", "no-reply", "donotreply", "do-not-reply", "newsletter", "marketing",
                                          "mailer", "notifications", "notification", "promo", "offers", "deals", "digest"]

    public static func isBulk(headers: MailHeaders, from: EmailAddress) -> Bool {
        if bulkHeaders.contains(where: { headers[$0] != nil }) { return true }
        let precedence = (headers["precedence"] ?? "").lowercased()
        if precedence.contains("bulk") || precedence.contains("list") || precedence.contains("junk") { return true }
        if (headers["auto-submitted"] ?? "").lowercased().hasPrefix("auto-generated") { return true }
        let local = from.address.split(separator: "@").first.map { $0.lowercased() } ?? ""
        func matches(_ parts: [String]) -> Bool {
            parts.contains { local == $0 || local.hasPrefix($0 + "+") || local.hasPrefix($0 + ".") || local.hasPrefix($0 + "-") }
        }
        if matches(automatedOnlyLocalParts) { return true }
        // A person answering you from support@, info@ or hello@ is a conversation, not a mailing:
        // the address alone only counts when the email isn't a reply.
        if isReply(headers) { return false }
        return matches(bulkLocalParts)
    }

    /// The email answers an earlier one (it names the email it replies to).
    static func isReply(_ headers: MailHeaders) -> Bool {
        if let r = headers["in-reply-to"], r.contains("<") { return true }
        let subject = (headers.decoded("subject") ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        return subject.hasPrefix("re:") || subject.hasPrefix("re ") || subject.hasPrefix("aw:") || subject.hasPrefix("sv:")
    }

    /// The verdict of the mail provider that received the email for you (the topmost Authentication-Results).
    /// Older ones were added by servers along the way (a forwarding address, a mailing list) or by the sender
    /// itself, so they can't be trusted and often "fail" for mail that is perfectly fine.
    public static func ownAuthResults(_ headers: MailHeaders) -> String {
        (headers.all("authentication-results").first ?? "").lowercased()
    }

    /// True when the sender's domain vouched for the message (or no verdict was recorded).
    static func authenticated(_ headers: MailHeaders) -> Bool {
        let auth = ownAuthResults(headers)
        if auth.isEmpty { return true }
        if auth.contains("dmarc=fail") { return false }
        // One good signature is enough; mailing lists often add a second one that breaks the first.
        if auth.contains("dkim=fail") && !auth.contains("dkim=pass") { return false }
        return auth.contains("dkim=pass") || auth.contains("dmarc=pass") || auth.contains("spf=pass")
    }

    /// Mail about getting into an account you just made or use: confirm your email, activate your account,
    /// a sign-in link, a password reset. Wanted the moment it arrives, even from a no-reply address with
    /// newsletter links in its footer.
    static let accountAccessPhrases = [
        "confirm your account", "confirm your email", "confirm your e-mail", "confirm your address",
        "confirm your registration", "confirm your sign up", "confirm your signup", "confirm your sign-up",
        "confirm your subscription", "please confirm your", "verify your email", "verify your e-mail",
        "verify your account", "verify your address", "verify your identity", "email verification",
        "email confirmation", "e-mail confirmation", "verification link", "confirmation link",
        "activate your account", "activate your membership", "account activation", "activation link",
        "complete your registration", "complete your sign up", "complete your signup", "finish signing up",
        "finish setting up your account", "password reset", "reset your password", "reset password",
        "magic link", "sign-in link", "sign in link", "login link", "log in link", "log-in link",
        "new sign-in", "new login", "security alert",
    ]

    /// An account confirmation, sign-in link or password reset ("Confirm your account on CourtListener.com").
    public static func isAccountAccess(subject: String, snippet: String) -> Bool {
        let subjectText = " " + subject.lowercased() + " "
        let text = subjectText + snippet.lowercased() + " "
        guard accountAccessPhrases.contains(where: { text.contains($0) }) else { return false }
        // "Confirm your email for 20% off" is marketing.
        if promoWords.contains(where: { subjectText.contains($0) }) { return false }
        if strongPromotionWords.contains(where: { text.contains($0) }) { return false }
        return true
    }

    /// Money, security or account mail from a sender that checks out.
    public static func isAccountAlert(subject: String, snippet: String, headers: MailHeaders, bulk: Bool = false) -> Bool {
        let text = " " + (subject + " " + snippet).lowercased() + " "
        // Bulk mail only counts when the alert is in the subject line itself.
        let lookIn = bulk ? " " + subject.lowercased() + " " : text
        var hit = alertPhrases.contains(where: { lookIn.contains($0) })
        if !hit && !bulk { hit = personalAlertPhrases.contains(where: { text.contains($0) }) }
        guard hit else { return false }
        if promoWords.contains(where: { text.contains($0) }) { return false }
        return authenticated(headers)
    }

    /// Things you have to act on, even when they come from automated senders:
    /// documents to sign, packages arriving, bills coming due.
    static let actionPhrases = [
        // signatures
        "please docusign", "review and sign", "signature requested", "signature request", "awaiting your signature",
        "needs your signature", "sign the document", "please sign", "ready for signature", "requests your signature",
        "has sent you a document", "sent you a document to review",
        // packages
        "out for delivery", "has been delivered", "was delivered", "package delivered", "delivered today",
        "arriving today", "delivery attempt", "ready for pickup", "delivery exception", "missed delivery",
        // bills
        "payment due", "bill is due", "invoice is due", "is past due", "payment is overdue",
    ]
    static let signatureDomains = ["docusign.net", "docusign.com", "hellosign.com", "dropboxsign.com", "pandadoc.com",
                                   "echosign.com", "adobesign.com", "signnow.com"]

    /// A document to sign, a package arriving, a bill due — from a sender that checks out.
    public static func needsAction(subject: String, snippet: String, from: EmailAddress, headers: MailHeaders, bulk: Bool) -> Bool {
        let domain = from.address.split(separator: "@").last.map { $0.lowercased() } ?? ""
        let text = " " + (subject + " " + snippet).lowercased() + " "
        let lookIn = bulk ? " " + subject.lowercased() + " " : text
        let fromSigningService = signatureDomains.contains { domain == $0 || domain.hasSuffix("." + $0) }
        let hit = fromSigningService || actionPhrases.contains { lookIn.contains($0) }
        guard hit else { return false }
        if !fromSigningService && promoWords.contains(where: { text.contains($0) }) { return false }
        return authenticated(headers)
    }

    /// The label an email gets on its own merits, ignoring a star (used when a star is taken off).
    public static func categoryIgnoringStar(_ m: MailMessage, isKnownContact: Bool) -> MailCategory {
        let c = categorize(from: m.from, subject: m.subject, snippet: m.snippet, headers: MailHeaders(),
                           spam: SpamVerdict(score: 0, reasons: []), isKnownContact: isKnownContact,
                           isFlagged: false, toMe: true)
        return c.belongsInInbox ? c : .everyday
    }

    /// A sign-in, verification or one-time code ("Your login code is 545090"). These are wanted the
    /// moment they arrive, so they're never Spam or Noise when the sender checks out.
    public static func isLoginCode(subject: String, snippet: String) -> Bool {
        let text = (subject + " " + snippet).lowercased()
        let named = #"(verification|verify|login|log-in|log in|sign-in|sign in|signin|security|one-time|one time|confirmation|access|authentication|2fa|otp)\s+(code|pin|passcode)"#
        let hasNamedCode = text.range(of: named, options: .regularExpression) != nil
        let hasDigits = text.range(of: #"\b\d{4,8}\b"#, options: .regularExpression) != nil
        let yourCodeIs = text.range(of: #"(your|the)\s+code\s+is\s*:?\s*\d{4,8}"#, options: .regularExpression) != nil
            || text.range(of: #"\b\d{4,8}\s+is\s+your\b[^.\n]{0,30}\bcode\b"#, options: .regularExpression) != nil
        return (hasNamedCode && hasDigits) || yourCodeIs
    }

    public static func categorize(
        from: EmailAddress, subject: String, snippet: String, headers: MailHeaders,
        spam: SpamVerdict, isKnownContact: Bool, isFlagged: Bool, toMe: Bool
    ) -> MailCategory {
        // A login code from a sender that checks out goes straight to the Inbox, unless the
        // filter is all but certain it's a fake.
        if isLoginCode(subject: subject, snippet: snippet), authenticated(headers), spam.score < 0.9 {
            return .alert
        }
        // Same for "confirm your account", sign-in links and password resets.
        if isAccountAccess(subject: subject, snippet: snippet), authenticated(headers), spam.score < 0.9 {
            return .alert
        }
        if spam.isSpam { return .spam }
        let bulk = isBulk(headers: headers, from: from)
        if isAccountAlert(subject: subject, snippet: snippet, headers: headers, bulk: bulk) { return .alert }
        if needsAction(subject: subject, snippet: snippet, from: from, headers: headers, bulk: bulk) { return .important }
        if isFlagged || isKnownContact { return .important }
        let text = (subject + " " + snippet).lowercased()
        // Receipts come from shops' systems. A person writing "I sent you the receipt" or "it was delivered"
        // is a conversation and stays in the Inbox.
        let automated = bulk || local(from, matches: automatedLocalParts) || local(from, matches: promotionLocalParts)
        if automated && receiptWords.contains(where: { text.contains($0) }) { return .receipt }
        if bulk { return isNewsletter(from: from, subject: subject, snippet: snippet, headers: headers) ? .newsletter : .promotion }
        // Not addressed to this exact address (an alias, a forwarding address, a group, a Bcc) used to be sent to
        // Noise, which hid real mail. Mass mail almost always carries list headers, so it was caught above.
        if personalSignals.contains(where: { text.contains($0) }) { return .important }
        return .everyday
    }

    // MARK: Newsletters vs promotions

    /// Headers and hosts of the services people use to publish newsletters.
    static let newsletterHeaders = ["x-substack", "x-beehiiv-type", "x-convertkit", "x-ghost-mail", "x-buttondown",
                                    "x-kit-subscriber", "x-revue"]
    static let newsletterHosts = ["substack.com", "beehiiv.com", "ghost.io", "buttondown.email", "buttondown.com",
                                  "convertkit.com", "kit.com", "mailerlite.com", "every.to", "medium.com"]
    /// Clearly selling something, wherever it appears.
    static let strongPromotionWords = ["% off", "shop now", "buy now", "order now", "free shipping", "free gift", "coupon",
                                       "promo code", "flash sale", "sale ends", "deals end", "your cart", "back in stock",
                                       "price drop", "last chance", "ends tonight", "points"]
    /// Senders that sell, or that send automated notices rather than something to read.
    static let promotionLocalParts = ["deals", "offers", "offer", "promo", "promos", "promotions", "marketing", "sales",
                                      "shop", "store", "rewards", "recommendations", "jobs", "jobalerts"]
    static let automatedLocalParts = ["noreply", "no-reply", "donotreply", "do-not-reply", "notifications", "notification",
                                      "notify", "alerts", "alert", "account", "accounts", "security", "support", "billing",
                                      "orders", "order", "receipts", "shipping", "service", "help", "mailer-daemon"]

    private static func local(_ a: EmailAddress, matches parts: [String]) -> Bool {
        let local = a.address.split(separator: "@").first.map { $0.lowercased() } ?? ""
        return parts.contains { local == $0 || local.hasPrefix($0 + "+") || local.hasPrefix($0 + ".") || local.hasPrefix($0 + "-") || local.hasPrefix($0 + "_") }
    }

    /// Bulk mail that is something to read (an essay, a daily word, a news digest), not a sale or an automated notice.
    public static func isNewsletter(from: EmailAddress, subject: String, snippet: String, headers: MailHeaders) -> Bool {
        let subjectText = " " + subject.lowercased() + " "
        let text = subjectText + snippet.lowercased() + " "
        if strongPromotionWords.contains(where: { text.contains($0) }) { return false }
        if promoWords.contains(where: { subjectText.contains($0) }) { return false }
        if newsletterHeaders.contains(where: { headers[$0] != nil }) { return true }
        let listID = (headers["list-id"] ?? "").lowercased()
        let domain = from.address.split(separator: "@").last.map { $0.lowercased() } ?? ""
        if newsletterHosts.contains(where: { domain == $0 || domain.hasSuffix("." + $0) || listID.contains($0) }) { return true }
        if local(from, matches: promotionLocalParts) || local(from, matches: automatedLocalParts) { return false }
        return true
    }

    /// One-time move for mail sorted before newsletters had their own place: real newsletters waiting in
    /// Noise move to Newsletters, the rest of Noise's "newsletters" become promotions. Senders you sent to
    /// Noise yourself stay there.
    public static func splitNewsletters(_ messages: inout [MailMessage], lists: SenderLists) {
        for i in messages.indices where messages[i].category == .newsletter {
            let m = messages[i]
            if isNewsletter(from: m.from, subject: m.subject, snippet: m.snippet, headers: MailHeaders()) {
                if m.folder == .noise && lists.rule(for: m.from.address) == nil && !lists.isNoiseSender(m.from) {
                    messages[i].folder = .newsletters
                }
            } else {
                messages[i].category = .promotion
            }
        }
    }

    /// Where a message should live. The user's sender rules always win.
    public static func folder(for category: MailCategory, from: EmailAddress, lists: SenderLists) -> MailFolder {
        switch lists.rule(for: from.address) {
        case .block: return .spam
        case .inbox: return .inbox
        case .noise: return .noise
        case nil: break
        }
        if lists.isInboxSender(from) && category != .spam { return .inbox }
        if lists.isNoiseSender(from) { return .noise }
        if category == .spam { return .spam }
        if category == .newsletter { return .newsletters }
        return category.belongsInInbox ? .inbox : .noise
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
        let searchText = MIMEParser.searchText(headers: headers, partialBody: partial)
        let date = MailDate.parse(headers["date"]) ?? fetched.internalDate ?? Date()
        let messageID = headers["message-id"]?.trimmingCharacters(in: .whitespaces) ?? ""
        var refs = (headers["references"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.hasPrefix("<") }
        // Some mail apps only say which email they answer in In-Reply-To.
        for id in (headers["in-reply-to"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
            where id.hasPrefix("<") && !refs.contains(id) { refs.append(id) }
        let contentType = HeaderValue(headers["content-type"] ?? "text/plain")
        let hasAttachments = !fetched.attachments.isEmpty || (fetched.attachments.isEmpty && fetched.header != nil && contentType.value == "multipart/mixed" && fetched.size > 60_000)
        let me = account.email.lowercased()
        let toMe = (to + cc).contains { $0.address.lowercased() == me }

        var verdict: SpamVerdict
        if folder == .sent {
            verdict = SpamVerdict(score: 0, reasons: [])
        } else {
            verdict = filter.evaluate(SpamInput(from: from, replyTo: replyTo, subject: subject, body: snippet, headers: headers))
        }
        // The provider's own spam filter already let this into the Inbox. Overruling it (and filing the
        // email into the server's Spam folder) takes near-certainty, or a sender you blocked yourself.
        if folder == .inbox, account.provider != .other, verdict.isSpam,
           verdict.score < SpamFilter.overruleInboxThreshold, !filter.lists.isBlocked(from) {
            verdict.score = SpamFilter.uncertainLow + (SpamFilter.spamThreshold - SpamFilter.uncertainLow) / 2
        }
        let known = filter.lists.contacts.contains(from.address.lowercased())
        var category = Categorizer.categorize(from: from, subject: subject, snippet: snippet, headers: headers,
                                              spam: verdict, isKnownContact: known, isFlagged: fetched.isFlagged, toMe: toMe)
        var resolvedFolder = folder
        if folder == .spam { category = .spam }
        if folder == .inbox {
            resolvedFolder = Categorizer.folder(for: category, from: from, lists: filter.lists)
            if resolvedFolder == .spam { category = .spam }
        }
        let bulk = Categorizer.isBulk(headers: headers, from: from)
        let isNew = resolvedFolder == .inbox && category == .everyday && !bulk
            && !filter.lists.isInboxSender(from) && fetched.flags.isEmpty

        return MailMessage(
            id: "\(account.id)|\(serverMailbox)|\(fetched.uid)",
            accountID: account.id, uid: fetched.uid, serverMailbox: serverMailbox, messageID: messageID,
            from: from, replyTo: replyTo, to: to, cc: cc, subject: subject.isEmpty ? "(No subject)" : subject,
            date: date, snippet: snippet, isRead: fetched.isSeen, isFlagged: fetched.isFlagged,
            folder: resolvedFolder, category: category, spamScore: verdict.score, references: refs,
            hasAttachments: hasAttachments, isBulk: bulk,
            spamReasons: verdict.reasons,
            unsubscribe: UnsubscribeInfo.parse(headers["list-unsubscribe"], post: headers["list-unsubscribe-post"]),
            newSender: isNew ? true : nil,
            attachments: fetched.attachments.isEmpty ? nil : fetched.attachments,
            searchText: searchText.isEmpty ? nil : searchText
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
    /// Server folder where Noise is filed so other mail apps stay tidy too.
    public var noise: String?
    /// The account's Drafts folder, where drafts are copied so they appear on every device.
    public var drafts: String?

    public init() {}

    public static let noiseFolderName = "Noise"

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
        roles.drafts = find("\\Drafts", names: ["[Gmail]/Drafts", "[Google Mail]/Drafts", "Drafts", "INBOX.Drafts", "Draft"])
        roles.noise = boxes.first(where: { $0.displayName.caseInsensitiveCompare(noiseFolderName) == .orderedSame
            || $0.displayName.caseInsensitiveCompare("INBOX." + noiseFolderName) == .orderedSame })?.name
        return roles
    }

    public func serverName(for folder: MailFolder) -> String? {
        switch folder {
        case .inbox, .later, .newsletters: return inbox
        case .noise: return noise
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
    public var alerts: Int
    /// Bulk mail kept out of the Inbox today.
    public var keptOutToday: Int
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
            alerts: unreadInbox.filter { $0.category == .alert }.count,
            keptOutToday: messages.filter { ($0.folder == .noise || $0.folder == .spam) && $0.date >= startOfDay }.count,
            snoozed: snoozed.count,
            nextWake: snoozed.compactMap(\.snoozedUntil).min(),
            topImportant: Array(inbox.filter { $0.category == .important || $0.category == .alert }
                .sorted { $0.date > $1.date }.prefix(5))
        )
    }

    /// Short line for the menu bar.
    public var headline: String {
        let needs = important + alerts
        if needs > 0 { return needs == 1 ? "1 email needs you" : "\(needs) emails need you" }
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

    /// The read state to keep when a sync reports the server's flags for an email. An email that woke from
    /// Later is unread on this device before the server has heard (`wokenUnread`): the server's older
    /// "read" must not flip it back. Once the server reports it unread too, it's settled and leaves the set.
    public static func syncedIsRead(id: String, local: Bool, server: Bool, wokenUnread: inout Set<String>) -> Bool {
        guard wokenUnread.contains(id) else { return server }
        if !server { wokenUnread.remove(id); return false }
        return local
    }
}

// MARK: - Notifications

/// Decides which new emails are worth interrupting you for. Only people who matter and
/// money/security/account alerts — never Noise, Spam or anything you've already seen.
public enum NotificationPlanner {
    /// `muted` / `forced`: ids a user rule said never / always to notify about.
    public static func worthNotifying(_ messages: [MailMessage], alreadyNotified: Set<String>,
                                      previousSync: Date?, now: Date = Date(),
                                      muted: Set<String> = [], forced: Set<String> = []) -> [MailMessage] {
        // On the very first sync everything is "new"; don't flood the lock screen with old mail.
        guard let previousSync else { return [] }
        let cutoff = min(previousSync, now).addingTimeInterval(-15 * 60)
        return messages
            .filter { !$0.isRead && !alreadyNotified.contains($0.id) && !muted.contains($0.id) }
            .filter { ($0.folder == .inbox && ($0.category == .important || $0.category == .alert)) || forced.contains($0.id) }
            .filter { $0.date >= cutoff }
            .sorted { $0.date > $1.date }
    }

    /// Badge on the app icon: emails that need you.
    public static func badge(for messages: [MailMessage]) -> Int {
        messages.filter { $0.folder == .inbox && !$0.isRead && ($0.category == .important || $0.category == .alert) }.count
    }
}
