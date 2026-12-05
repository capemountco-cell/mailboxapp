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

    /// A reply to an email you sent is wanted mail: newly arrived ones that our filter put in Spam, Noise or
    /// Newsletters while they were in the server's Inbox go back to the Inbox. Senders you blocked or sent to
    /// Noise yourself keep their place, and so does anything you moved. Returns the ids that moved.
    @discardableResult
    public static func rescueReplies(_ messages: inout [MailMessage], arrived: Set<String>, sentMessageIDs: Set<String>,
                                     inboxes: Set<String>, lists: SenderLists) -> Set<String> {
        guard !arrived.isEmpty, !sentMessageIDs.isEmpty else { return [] }
        var moved = Set<String>()
        for i in messages.indices where arrived.contains(messages[i].id) {
            let m = messages[i]
            guard [MailFolder.spam, .noise, .newsletters].contains(m.folder), inboxes.contains(m.serverMailbox),
                  !lists.isBlocked(m.from), lists.rule(for: m.from.address) == nil, !lists.isNoiseSender(m.from),
                  m.references.contains(where: { sentMessageIDs.contains($0) }) else { continue }
            messages[i].folder = .inbox
            if messages[i].category == .spam { messages[i].category = .everyday }
            messages[i].spamReasons = []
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

    /// The server renumbered a folder (its UIDVALIDITY changed), so every cached number in it now points at
    /// a different email, or none. Emails waiting in Later are kept (they come back when due), but they give
    /// up the old number and id: kept, the old id would swallow the different email that now has that number,
    /// and an action on the snoozed email would move that other email on the server.
    /// Returns the ids that were released.
    @discardableResult
    public static func releaseNumbers(_ messages: inout [MailMessage], renumbered: Set<String>) -> Set<String> {
        guard !renumbered.isEmpty else { return [] }
        var released = Set<String>()
        for i in messages.indices where messages[i].folder == .later && renumbered.contains(messages[i].id) {
            released.insert(messages[i].id)
            messages[i].id = "\(messages[i].id)|unnumbered-\(UUID().uuidString)"
            messages[i].uid = 0
        }
        return released
    }

    /// An email the app holds without a server number (uid 0: moved on a server that doesn't report new
    /// numbers, or released by `releaseNumbers`) that has just been downloaded again from the same folder.
    /// The cached copy takes the new number, keeping where you put it (Later, Noise...), instead of the
    /// download being added as a second copy. Returns the cached copy's index, or nil when there is none.
    @discardableResult
    /// After a move whose new server number wasn't reported: can the email stay on screen without a number?
    /// Yes when it has a Message-ID (the next check matches the downloaded copy to it with `adoptNumber`, so it
    /// never shows twice), and always in folders the app doesn't download afresh. Otherwise (no Message-ID in
    /// a folder that is downloaded) it is dropped and comes back with the next check.
    public static func keepsWithoutNumber(_ message: MailMessage) -> Bool {
        !message.messageID.isEmpty || [MailFolder.archive, .trash, .noise, .spam].contains(message.folder)
    }

    public static func adoptNumber(from incoming: MailMessage, into messages: inout [MailMessage]) -> Int? {
        guard !incoming.messageID.isEmpty, incoming.uid != 0,
              let i = messages.firstIndex(where: {
                  $0.uid == 0 && $0.accountID == incoming.accountID && $0.serverMailbox == incoming.serverMailbox
                      && $0.messageID == incoming.messageID
              }) else { return nil }
        messages[i].id = incoming.id
        messages[i].uid = incoming.uid
        messages[i].isRead = incoming.isRead
        messages[i].isFlagged = incoming.isFlagged
        return i
    }
}
