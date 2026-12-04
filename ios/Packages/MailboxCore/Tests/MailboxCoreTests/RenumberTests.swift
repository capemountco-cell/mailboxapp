import XCTest
@testable import MailboxCore

/// The cache update the app runs after each check (MailboxModel.merge), reduced to what decides
/// which emails are kept: removed ones go (Later stays), new ones are adopted or added.
private func merge(_ result: SyncResult, into messages: inout [MailMessage]) {
    InboxGuard.releaseNumbers(&messages, renumbered: result.renumberedIDs)
    messages.removeAll { result.removedIDs.contains($0.id) && $0.folder != .later }
    for incoming in result.messages {
        if let i = messages.firstIndex(where: { $0.id == incoming.id }) {
            messages[i].isRead = incoming.isRead
        } else if InboxGuard.adoptNumber(from: incoming, into: &messages) == nil {
            messages.append(incoming)
        }
    }
}

final class RenumberedFolderTests: XCTestCase {
    /// The server renumbers the Inbox while an email waits in Later. The snoozed email must not keep its old
    /// number: another email now has it, and would otherwise never show (and archiving the snoozed email
    /// would archive that other one on the server).
    func testSnoozedEmailGivesUpItsNumberWhenTheFolderIsRenumbered() async throws {
        let server = FakeIMAPServer()
        let snoozedRaw = Samples.message(from: "A <a@a.com>", subject: "Snoozed", body: "x")
        server.boxes["INBOX"] = [
            .init(uid: 1, raw: snoozedRaw, flags: []),
            .init(uid: 2, raw: Samples.message(from: "B <b@b.com>", subject: "Other", body: "x"), flags: []),
        ]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        let first = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                          known: [:], filter: SpamFilter(), wholeFolder: true)
        var cache: [MailMessage] = []
        merge(first, into: &cache)
        let snoozeDate = Date().addingTimeInterval(86_400)
        let i = try XCTUnwrap(cache.firstIndex { $0.subject == "Snoozed" })
        cache[i].folder = .later
        cache[i].snoozedUntil = snoozeDate

        // Renumbered: number 1 is now a different email, and the snoozed one is number 3.
        server.uidValidity = 43
        server.boxes["INBOX"] = [
            .init(uid: 1, raw: Samples.message(from: "C <c@c.com>", subject: "Different", body: "x"), flags: []),
            .init(uid: 2, raw: server.boxes["INBOX"]![1].raw, flags: []),
            .init(uid: 3, raw: snoozedRaw, flags: []),
        ]
        var known: [UInt32: MailMessage] = [:]
        for m in cache where m.uid != 0 { known[m.uid] = m }
        let second = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: known, filter: SpamFilter(), knownValidity: 42, wholeFolder: true)
        XCTAssertEqual(second.renumberedIDs.count, 2)
        merge(second, into: &cache)

        XCTAssertTrue(cache.contains { $0.subject == "Different" }, "the email that took number 1 must show")
        let snoozed = cache.filter { $0.subject == "Snoozed" }
        XCTAssertEqual(snoozed.count, 1, "one copy of the snoozed email")
        XCTAssertEqual(snoozed.first?.folder, .later, "still waiting in Later")
        XCTAssertEqual(snoozed.first?.snoozedUntil, snoozeDate)
        XCTAssertEqual(snoozed.first?.uid, 3, "points at its own new number, not at the other email")
        XCTAssertEqual(Set(cache.map(\.id)).count, cache.count, "no duplicate ids")
    }

    /// Several emails filed into Noise on a server that doesn't report new numbers are kept without one
    /// (uid 0). When Noise is next downloaded, each takes its new number instead of showing twice.
    func testEmailsMovedWithoutNewNumbersAreNotDuplicated() {
        func msg(_ id: String, uid: UInt32, box: String, mid: String) -> MailMessage {
            MailMessage(id: id, accountID: "a", uid: uid, serverMailbox: box, messageID: mid,
                        from: EmailAddress(address: "x@x.com"), subject: mid, date: Date(), snippet: "",
                        folder: .noise, category: .promotion)
        }
        var cache = [msg("a|INBOX|5", uid: 0, box: "Noise", mid: "<1@x>"),
                     msg("a|INBOX|6", uid: 0, box: "Noise", mid: "<2@x>")]
        let result = SyncResult(messages: [msg("a|Noise|11", uid: 11, box: "Noise", mid: "<1@x>"),
                                           msg("a|Noise|12", uid: 12, box: "Noise", mid: "<2@x>")],
                                removedIDs: [])
        merge(result, into: &cache)
        XCTAssertEqual(cache.count, 2)
        XCTAssertEqual(Set(cache.map(\.uid)), [11, 12])
        XCTAssertEqual(Set(cache.map(\.id)), ["a|Noise|11", "a|Noise|12"])
    }

    /// "Not spam" on a server that doesn't report the email's new number: the email stays in the Inbox
    /// (instead of vanishing until the next check), and that check gives it its number without a second copy.
    func testNotSpamWithoutNewNumberKeepsTheEmailAndShowsItOnce() async throws {
        let server = FakeIMAPServer()
        let raw = Samples.message(from: "Friend <f@f.com>", subject: "Not junk", body: "x")
        server.boxes["INBOX"] = [.init(uid: 5, raw: raw, flags: [])]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .icloud, email: "me@icloud.com", displayName: "Me")
        let synced = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: [:], filter: SpamFilter(), wholeFolder: true)
        // Our copy as it was in Spam, after the user tapped "Not spam" (shown in the Inbox at once).
        var mine = try XCTUnwrap(synced.messages.first)
        mine.serverMailbox = "Junk"; mine.uid = 9; mine.id = "\(account.id)|Junk|9"; mine.folder = .inbox
        var cache = [mine]

        // The server moved it but reported no new number: what MailboxModel.relocate does.
        XCTAssertTrue(InboxGuard.keepsWithoutNumber(cache[0]), "an email with a Message-ID stays on screen")
        cache[0].serverMailbox = "INBOX"; cache[0].uid = 0

        let next = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                         known: [:], filter: SpamFilter(), wholeFolder: true)
        merge(next, into: &cache)
        XCTAssertEqual(cache.count, 1, "shown once, not twice")
        XCTAssertEqual(cache.first?.uid, 5)
        XCTAssertEqual(cache.first?.folder, .inbox)

        // Without a Message-ID it can't be matched later, so it is dropped and simply comes back with the check.
        var anonymous = mine; anonymous.messageID = ""
        XCTAssertFalse(InboxGuard.keepsWithoutNumber(anonymous))
        anonymous.folder = .archive
        XCTAssertTrue(InboxGuard.keepsWithoutNumber(anonymous))
    }
}
