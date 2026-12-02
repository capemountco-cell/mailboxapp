import XCTest
@testable import MailboxCore

/// Gmail sometimes refuses one email in a batch. That must never hide the other emails, or that one.
final class MissingMailTests: XCTestCase {
    func testOneUnreadableEmailDoesNotHideTheRest() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = [
            .init(uid: 21, raw: Samples.message(from: "Castlery <hello@castlery.com>", subject: "Cyber Monday Sale", body: "Up to 30% off."), flags: []),
            .init(uid: 22, raw: Samples.message(from: "GitHub <notifications@github.com>", subject: "New sign-in", body: "A new device signed in."), flags: []),
            .init(uid: 23, raw: Samples.message(from: "Inspiration Daily <daily@inspo.com>", subject: "Today's pick", body: "Something nice."), flags: []),
        ]
        server.unreadable = [22]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        let roles = MailboxRoles()

        let result = try await engine.sync(account, password: "app-pass", roles: roles, folder: .inbox,
                                           known: [:], filter: SpamFilter(), days: 100_000)
        let subjects = Set(result.messages.map(\.subject))
        XCTAssertEqual(subjects, ["Cyber Monday Sale", "New sign-in", "Today's pick"])
        XCTAssertTrue(server.commands.contains { $0.hasPrefix("UID FETCH 22 (UID FLAGS INTERNALDATE RFC822.SIZE BODY.PEEK[HEADER])") })
    }

    func testPartialAnswerIsKeptOnlyWhenAsked() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = [
            .init(uid: 5, raw: Samples.message(from: "A <a@a.com>", subject: "One", body: "x"), flags: []),
            .init(uid: 6, raw: Samples.message(from: "B <b@b.com>", subject: "Two", body: "y"), flags: []),
        ]
        server.unreadable = [6]
        let client = IMAPClient(transport: server.transport())
        try await client.connect()
        try await client.login(username: "me@gmail.com", password: "app-pass")
        _ = try await client.select("INBOX")
        let got = try await client.fetchSummaries(uids: [5, 6])
        XCTAssertEqual(got.map(\.uid), [5])
    }
}

final class BusyInboxTests: XCTestCase {
    func testEmailsPastTheDownloadLimitAreNotRemoved() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = (1...5).map {
            .init(uid: UInt32($0), raw: Samples.message(from: "A <a@a.com>", subject: "Mail \($0)", body: "x"), flags: [])
        }
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        let first = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                          known: [:], filter: SpamFilter(), days: 100_000, limit: 5)
        var known: [UInt32: MailMessage] = [:]
        for m in first.messages { known[m.uid] = m }
        server.boxes["INBOX"]! += [6, 7].map {
            .init(uid: UInt32($0), raw: Samples.message(from: "A <a@a.com>", subject: "Mail \($0)", body: "x"), flags: [])
        }
        let second = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: known, filter: SpamFilter(), days: 100_000, limit: 5)
        XCTAssertTrue(second.removedIDs.isEmpty, "older emails still on the server must stay in the app")
    }
}

final class OldInboxMailTests: XCTestCase {
    /// An email still in the Inbox shows up however old it is, and a big inbox fills in over a few checks.
    func testInboxShowsOldMailAndFillsInNewestFirst() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = (1...7).map {
            .init(uid: UInt32($0), raw: Samples.message(from: "A <a@a.com>", subject: "Mail \($0)", body: "x"), flags: [])
        }
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        let first = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                          known: [:], filter: SpamFilter(), limit: 3, wholeFolder: true)
        XCTAssertEqual(Set(first.messages.map(\.uid)), [5, 6, 7], "newest first")
        var known: [UInt32: MailMessage] = [:]
        for m in first.messages { known[m.uid] = m }
        let second = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: known, filter: SpamFilter(), limit: 3, wholeFolder: true)
        XCTAssertEqual(Set(second.messages.map(\.uid)), [2, 3, 4, 5, 6, 7], "the next older ones come down, the rest stay")
        XCTAssertTrue(second.removedIDs.isEmpty)
    }

    /// An old email that leaves the Inbox (archived elsewhere) leaves the app too.
    func testOldMailArchivedElsewhereIsRemoved() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = (1...2).map {
            .init(uid: UInt32($0), raw: Samples.message(from: "A <a@a.com>", subject: "Mail \($0)", body: "x"), flags: [])
        }
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        let first = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                          known: [:], filter: SpamFilter(), wholeFolder: true)
        var known: [UInt32: MailMessage] = [:]
        for var m in first.messages { m.date = Date(timeIntervalSince1970: 0); known[m.uid] = m }
        server.boxes["INBOX"]!.removeAll { $0.uid == 1 }
        let second = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: known, filter: SpamFilter(), wholeFolder: true)
        XCTAssertEqual(second.removedIDs, [known[1]!.id])
    }

    /// A months-old newsletter you kept in your Inbox isn't moved to Noise when it's first downloaded.
    func testOldKeptMailIsNotResorted() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = [.init(uid: 1, raw: Samples.message(from: "Shop <news@shop.com>", subject: "50% off everything",
                                                                   body: "Sale ends tonight. Unsubscribe here.",
                                                                   extraHeaders: "List-Unsubscribe: <mailto:u@shop.com>\n"), flags: ["\\Seen"])]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        let later = Date().addingTimeInterval(400 * 86_400) // the sample is dated July 2026: make it "old"
        let r = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                      known: [:], filter: SpamFilter(), now: later, wholeFolder: true)
        XCTAssertEqual(r.messages.first?.folder, .inbox)
        let recent = try await engine.sync(account, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: [:], filter: SpamFilter(), now: Date(timeIntervalSince1970: 1_784_000_000), wholeFolder: true)
        XCTAssertNotEqual(recent.messages.first?.folder, .inbox, "recent promotions are still sorted")
    }
}

final class DraftKeepTests: XCTestCase {
    func testDraftWithOnlyCcOrAttachmentIsKept() {
        XCTAssertTrue(Draft().isBlank)
        XCTAssertFalse(Draft(cc: "sam@x.com").isBlank)
        var d = Draft()
        d.attachments = [DraftAttachment(filename: "a.pdf", mimeType: "application/pdf", size: 10)]
        XCTAssertFalse(d.isBlank)
    }
}

final class BatchMoveTests: XCTestCase {
    func testUnknownNumberDoesNotSpoilABatchMove() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = [.init(uid: 4, raw: Samples.message(from: "A <a@a.com>", subject: "Keep", body: "x"), flags: [])]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        var roles = MailboxRoles(); roles.spam = "[Gmail]/Spam"
        let first = try await engine.sync(account, password: "app-pass", roles: roles, folder: .inbox,
                                          known: [:], filter: SpamFilter(), days: 100_000)
        var good = try XCTUnwrap(first.messages.first)
        var stale = good; stale.uid = 0; stale.id = "stale"
        good.folder = .spam
        let moved = try await engine.moveMany([good, stale], to: .spam, account: account, password: "app-pass", roles: roles)
        XCTAssertNotNil(moved[good.id])
        XCTAssertNil(moved["stale"])
        XCTAssertFalse(server.commands.contains { $0.contains("UID MOVE 0") || $0.contains(",0 ") })
    }
}
