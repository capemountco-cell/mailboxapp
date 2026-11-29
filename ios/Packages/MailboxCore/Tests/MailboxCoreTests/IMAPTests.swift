import XCTest
@testable import MailboxCore

final class IMAPTests: XCTestCase {
    func testTokenizerHandlesSectionsLiteralsAndLists() {
        let raw = "* 1 FETCH (UID 7 FLAGS (\\Seen \\Flagged) BODY[HEADER.FIELDS (FROM SUBJECT)] {12}\r\nSubject: Hi\n NIL \"quo\\\"ted\")\r\n"
        let tokens = IMAPTokenizer.tokenize(Data(raw.utf8))
        XCTAssertEqual(tokens[0], .atom("*"))
        guard let items = tokens[3].list else { return XCTFail("no list") }
        XCTAssertEqual(items[0], .atom("UID"))
        XCTAssertEqual(items[3].list?.count, 2)
        XCTAssertEqual(items[4], .atom("BODY[HEADER.FIELDS (FROM SUBJECT)]"))
        XCTAssertEqual(items[5].text, "Subject: Hi\n")
        XCTAssertEqual(items[6], .nilValue)
        XCTAssertEqual(items[7].text, "quo\"ted")
    }

    func testFetchParse() {
        let raw = "* 3 FETCH (UID 99 FLAGS (\\Seen) RFC822.SIZE 1234 BODY[TEXT]<0> {5}\r\nhello)\r\n"
        let msg = IMAPParse.fetch(IMAPTokenizer.tokenize(Data(raw.utf8)))
        XCTAssertEqual(msg?.uid, 99)
        XCTAssertEqual(msg?.isSeen, true)
        XCTAssertEqual(msg?.size, 1234)
        XCTAssertEqual(msg?.partialText, Data("hello".utf8))
    }

    func testLiteralLengthDetection() {
        XCTAssertEqual(IMAPClient.trailingLiteralLength(Data("* 1 FETCH (BODY[] {120}\r\n".utf8)), 120)
        XCTAssertEqual(IMAPClient.trailingLiteralLength(Data("A1 APPEND x {5+}\r\n".utf8)), 5)
        XCTAssertNil(IMAPClient.trailingLiteralLength(Data("* OK done\r\n".utf8)))
    }

    func testSequenceSetAndQuoting() {
        XCTAssertEqual(IMAPParse.sequenceSet([5, 1, 2, 3, 9, 10, 3]), "1:3,5,9:10")
        XCTAssertEqual(IMAPParse.quote("a\"b\\c"), "\"a\\\"b\\\\c\"")
    }

    func testCopyUID() {
        XCTAssertEqual(IMAPParse.copyUID("* OK [COPYUID 42 1:3,7 101:103,110] Done"), [1: 101, 2: 102, 3: 103, 7: 110])
        XCTAssertNil(IMAPParse.copyUID("M001 OK done"))
    }

    func testModifiedUTF7() {
        XCTAssertEqual(ModifiedUTF7.encode("Entwürfe"), "Entw&APw-rfe")
        XCTAssertEqual(ModifiedUTF7.decode("Entw&APw-rfe"), "Entwürfe")
        XCTAssertEqual(ModifiedUTF7.decode("Tom &- Jerry"), "Tom & Jerry")
        XCTAssertEqual(ModifiedUTF7.decode(ModifiedUTF7.encode("日本語 Mail")), "日本語 Mail")
    }

    func testRolesFromSpecialUse() {
        let boxes = [
            IMAPMailbox(name: "INBOX", delimiter: "/", attributes: []),
            IMAPMailbox(name: "Archive", delimiter: "/", attributes: ["\\Archive"]),
            IMAPMailbox(name: "Junk", delimiter: "/", attributes: []),
            IMAPMailbox(name: "Deleted Messages", delimiter: "/", attributes: []),
            IMAPMailbox(name: "Sent Messages", delimiter: "/", attributes: ["\\Sent"]),
        ]
        let roles = MailboxRoles.resolve(boxes, provider: .icloud)
        XCTAssertEqual(roles.archive, "Archive")
        XCTAssertEqual(roles.spam, "Junk")
        XCTAssertEqual(roles.trash, "Deleted Messages")
        XCTAssertEqual(roles.sent, "Sent Messages")
    }

    func testEndToEndSyncMoveAndBody() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = [
            .init(uid: 11, raw: Samples.message(from: "Jane Doe <jane@friends.com>", subject: "Lunch tomorrow?", body: "Can you do 12:30 at the usual place?"), flags: []),
            .init(uid: 12, raw: Samples.message(from: "\"PayPal Security\" <alert@secure-pay-verify.ru>", subject: "URGENT: verify your account", body: "Your account has been suspended. Click here http://192.168.4.20/login to verify your account now.", extraHeaders: "Authentication-Results: mx.google.com; spf=fail; dkim=fail; dmarc=fail"), flags: []),
            .init(uid: 13, raw: Samples.message(from: "Weekly Digest <newsletter@designweekly.com>", subject: "This week in design", body: "The best stories of the week.", extraHeaders: "List-Unsubscribe: <mailto:unsub@designweekly.com>\nAuthentication-Results: mx; dkim=pass; dmarc=pass"), flags: ["\\Seen"]),
        ]
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")

        let roles = try await engine.verify(account, password: "app-pass")
        XCTAssertEqual(roles.archive, "[Gmail]/All Mail")
        XCTAssertEqual(roles.spam, "[Gmail]/Spam")

        let result = try await engine.sync(account, password: "app-pass", roles: roles, folder: .inbox, known: [:], filter: SpamFilter())
        XCTAssertEqual(result.messages.count, 3)
        let byUID = Dictionary(uniqueKeysWithValues: result.messages.map { ($0.uid, $0) })
        XCTAssertEqual(byUID[11]?.from.name, "Jane Doe")
        XCTAssertEqual(byUID[11]?.category, .important)
        XCTAssertEqual(byUID[11]?.snippet, "Can you do 12:30 at the usual place?")
        XCTAssertEqual(byUID[12]?.folder, .spam)
        XCTAssertFalse(byUID[12]?.spamReasons.isEmpty ?? true)
        XCTAssertEqual(byUID[13]?.category, .newsletter)
        XCTAssertEqual(byUID[13]?.isRead, true)

        // Second sync only refreshes flags for known messages.
        let known = Dictionary(uniqueKeysWithValues: result.messages.map { ($0.uid, $0) })
        let again = try await engine.sync(account, password: "app-pass", roles: roles, folder: .inbox, known: known, filter: SpamFilter())
        XCTAssertEqual(again.messages.count, 3)
        XCTAssertFalse(server.commands.last(where: { $0.hasPrefix("UID FETCH") })?.contains("BODY.PEEK") ?? true)

        let moved = try await engine.move(byUID[11]!, to: .archive, account: account, password: "app-pass", roles: roles)
        XCTAssertEqual(moved?.mailbox, "[Gmail]/All Mail")
        XCTAssertEqual(moved?.uid, 500)
        XCTAssertEqual(server.boxes["[Gmail]/All Mail"]?.map(\.uid), [500])
        XCTAssertEqual(server.boxes["INBOX"]?.count, 2)

        // Bringing it back from Gmail's All Mail copies rather than moves (moving out of All Mail = delete).
        var archived = byUID[11]!
        archived.serverMailbox = "[Gmail]/All Mail"
        archived.uid = 500
        let back = try await engine.move(archived, to: .inbox, account: account, password: "app-pass", roles: roles)
        XCTAssertEqual(back?.mailbox, "INBOX")
        XCTAssertEqual(server.boxes["[Gmail]/All Mail"]?.map(\.uid), [500])
        XCTAssertTrue(server.commands.contains { $0.hasPrefix("UID COPY 500") })

        let body = try await engine.body(of: byUID[13]!, account: account, password: "app-pass")
        XCTAssertEqual(body.plainText, "The best stories of the week.")
    }

    func testWrongPasswordGivesFriendlyError() async {
        let server = FakeIMAPServer()
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        do {
            _ = try await engine.verify(account, password: "wrong")
            XCTFail("should fail")
        } catch let error as MailError {
            guard case .authenticationFailed = error else { return XCTFail("wrong error \(error)") }
            XCTAssertTrue(error.localizedDescription.contains("app password"))
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
