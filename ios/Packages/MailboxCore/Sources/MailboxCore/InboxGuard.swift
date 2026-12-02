import Foundation

/// Keeps mail that belongs in the Inbox from being hidden in Noise.
public enum InboxGuard {
    /// On Gmail a folder is a label, so one email can be in the Inbox and in Noise at once (for example after
    /// you moved it back to the Inbox in the Gmail app, which adds the Inbox label and keeps Noise). The app
    /// then holds two copies: one from INBOX and one from Noise. The Inbox wins: the INBOX copy is shown in
    /// the Inbox and the Noise copy is hidden.
    ///
    /// Returns the ids of the Noise copies to hide. The INBOX copies are put in the Inbox in place.
    /// Emails you sent to Noise or blocked with a sender rule keep their place.
    @discardableResult
    public static func preferInbox(_ messages: inout [MailMessage], accountID: String, roles: MailboxRoles,
                                   lists: SenderLists = SenderLists()) -> Set<String> {
        guard let noiseBox = roles.noise, noiseBox != roles.inbox else { return [] }
        var inNoise: [String: [Int]] = [:]
        var inInbox: [String: [Int]] = [:]
        for (i, m) in messages.enumerated() where m.accountID == accountID && !m.messageID.isEmpty {
            if m.serverMailbox == noiseBox { inNoise[m.messageID, default: []].append(i) }
            else if m.serverMailbox == roles.inbox { inInbox[m.messageID, default: []].append(i) }
        }
        var hidden = Set<String>()
        for (messageID, inboxCopies) in inInbox {
            guard let noiseCopies = inNoise[messageID] else { continue }
            for i in inboxCopies {
                let m = messages[i]
                if lists.isBlocked(m.from) || lists.rule(for: m.from.address) == .noise || lists.isNoiseSender(m.from) { continue }
                // Snoozed, archived or deleted here since: leave it where you put it.
                guard [MailFolder.inbox, .noise, .newsletters].contains(m.folder) else { continue }
                messages[i].folder = .inbox
                messages[i].newSender = nil
                if !messages[i].category.belongsInInbox { messages[i].category = .everyday }
                for j in noiseCopies { hidden.insert(messages[j].id) }
            }
        }
        return hidden
    }

    /// One-time clean-up for mail sorted before account emails were recognised: confirmations, sign-in links,
    /// password resets and codes that landed in Noise, Newsletters or Spam go back to the Inbox.
    /// Senders you blocked or gave a rule keep their place. Returns the ids that moved.
    @discardableResult
    public static func rescueAccountMail(_ messages: inout [MailMessage], lists: SenderLists,
                                         now: Date = Date(), days: Int = 30) -> Set<String> {
        let recent = now.addingTimeInterval(-Double(days) * 86_400)
        var moved = Set<String>()
        for i in messages.indices {
            let m = messages[i]
            guard [MailFolder.spam, .noise, .newsletters].contains(m.folder), m.date > recent,
                  !lists.isBlocked(m.from), lists.rule(for: m.from.address) == nil, !lists.isNoiseSender(m.from),
                  Categorizer.isLoginCode(subject: m.subject, snippet: m.snippet)
                    || Categorizer.isAccountAccess(subject: m.subject, snippet: m.snippet) else { continue }
            messages[i].folder = .inbox
            messages[i].category = .alert
            messages[i].spamReasons = []
            messages[i].newSender = nil
            moved.insert(m.id)
        }
        return moved
    }

    /// Trims the cache to `limit` emails. Emails waiting in Later are always kept (they come back when due),
    /// then Inbox mail newest first, then the rest, so a busy Spam or Noise folder can never push recent
    /// Inbox mail out of the app.
    public static func trim(_ messages: [MailMessage], limit: Int = 2000) -> [MailMessage] {
        guard messages.count > limit else { return messages }
        let sorted = messages.sorted { $0.date > $1.date }
        let later = sorted.filter { $0.folder == .later }
        let inbox = sorted.filter { $0.folder == .inbox }
        let rest = sorted.filter { $0.folder != .later && $0.folder != .inbox }
        return Array((inbox + rest).prefix(max(0, limit - later.count))) + later
    }
}
