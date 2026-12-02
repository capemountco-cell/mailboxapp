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
