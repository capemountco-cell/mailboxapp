import XCTest
@testable import MailboxCore

final class SMTPTests: XCTestCase {
    func testComposerBuildsValidMessageAndHidesBcc() {
        let m = OutgoingMessage(from: EmailAddress(name: "Zoë", address: "zoe@example.com"),
                                to: [EmailAddress(name: "Sam", address: "sam@example.com")],
                                bcc: [EmailAddress(address: "secret@example.com")],
                                subject: "Café plans", body: "See you at 5.\n.dot line",
                                inReplyTo: "<abc@x>", references: ["<abc@x>"])
        let built = MessageComposer.build(m, date: Date(timeIntervalSince1970: 0), messageID: "<id@example.com>")
        let text = String(decoding: built.data, as: UTF8.self)
        XCTAssertTrue(text.contains("Subject: =?UTF-8?B?"))
        XCTAssertTrue(text.contains("From: =?UTF-8?B?"))
        XCTAssertTrue(text.contains("To: \"Sam\" <sam@example.com>"))
        XCTAssertTrue(text.contains("In-Reply-To: <abc@x>"))
        XCTAssertFalse(text.contains("secret@example.com"))
        // Round trip through our own parser.
        let parsed = MIMEParser.extractBody(from: text)
        XCTAssertEqual(parsed.plainText, "See you at 5.\n.dot line")
        let stuffed = String(decoding: MessageComposer.dotStuff(built.data), as: UTF8.self)
        XCTAssertTrue(stuffed.contains("\r\n..dot line"))
        XCTAssertEqual(MessageComposer.replySubject("Re: Hi"), "Re: Hi")
        XCTAssertEqual(MessageComposer.replySubject("Hi"), "Re: Hi")
    }

    func testSMTPConversationWithStartTLS() async throws {
        var stage = 0
        let transport = FakeTransport(greeting: "220 smtp.fake ESMTP ready\r\n") { line in
            let l = line.uppercased()
            if l.hasPrefix("EHLO") {
                stage += 1
                return stage == 1 ? "250-smtp.fake\r\n250-STARTTLS\r\n250 SIZE 1000\r\n" : "250-smtp.fake\r\n250 AUTH PLAIN LOGIN\r\n"
            }
            if l.hasPrefix("STARTTLS") { return "220 go ahead\r\n" }
            if l.hasPrefix("AUTH PLAIN") { return "235 ok\r\n" }
            if l.hasPrefix("MAIL FROM") || l.hasPrefix("RCPT TO") { return "250 ok\r\n" }
            if l.hasPrefix("DATA") { return "354 send it\r\n" }
            if l.hasSuffix("\r\n.\r\n") { return "250 queued\r\n" }
            if l.hasPrefix("QUIT") { return "221 bye\r\n" }
            return "500 what\r\n"
        }
        let client = SMTPClient(transport: transport, security: .startTLS)
        let m = OutgoingMessage(from: EmailAddress(address: "me@icloud.com"), to: [EmailAddress(address: "a@b.com")],
                                cc: [EmailAddress(address: "c@d.com")], subject: "Hi", body: "Hello")
        let result = try await client.send(m, username: "me@icloud.com", password: "pw")
        XCTAssertTrue(transport.tlsStarted)
        XCTAssertTrue(result.messageID.hasSuffix("@icloud.com>"))
        XCTAssertEqual(transport.sent.filter { $0.hasPrefix("RCPT TO") }.count, 2)
    }

    func testSMTPAuthFailure() async {
        let transport = FakeTransport(greeting: "220 hi\r\n") { line in
            if line.hasPrefix("EHLO") { return "250-x\r\n250 AUTH PLAIN\r\n" }
            if line.hasPrefix("AUTH") { return "535 5.7.8 Username and Password not accepted\r\n" }
            return "250 ok\r\n"
        }
        let client = SMTPClient(transport: transport, security: .tls)
        let m = OutgoingMessage(from: EmailAddress(address: "me@gmail.com"), to: [EmailAddress(address: "a@b.com")], subject: "x", body: "y")
        do {
            _ = try await client.send(m, username: "me@gmail.com", password: "bad")
            XCTFail("expected failure")
        } catch let e as MailError {
            guard case .authenticationFailed = e else { return XCTFail("\(e)") }
        } catch { XCTFail("\(error)") }
        XCTAssertTrue(transport.closed, "a wrong password doesn't leave the connection open")
    }

    /// A recipient the server refuses for good (550) is a permanent rejection: a scheduled send stops retrying.
    func testRejectedRecipientIsPermanent() async {
        let transport = FakeTransport(greeting: "220 hi\r\n") { line in
            let l = line.uppercased()
            if l.hasPrefix("EHLO") { return "250-x\r\n250 AUTH PLAIN\r\n" }
            if l.hasPrefix("AUTH") { return "235 ok\r\n" }
            if l.hasPrefix("RCPT TO") { return "550 5.1.1 No such user here\r\n" }
            return "250 ok\r\n"
        }
        let client = SMTPClient(transport: transport, security: .tls)
        let m = OutgoingMessage(from: EmailAddress(address: "me@x.com"), to: [EmailAddress(address: "nobody@b.com")], subject: "x", body: "y")
        do {
            _ = try await client.send(m, username: "me@x.com", password: "pw")
            XCTFail("expected failure")
        } catch let e as MailError {
            XCTAssertTrue(e.isPermanentRejection, "\(e)")
            XCTAssertFalse(transport.sent.contains { $0.uppercased().hasPrefix("DATA") })
            XCTAssertTrue(transport.closed, "a refused send closes its connection")
        } catch { XCTFail("\(error)") }
        // A temporary refusal (4xx), a dropped line or "may have been sent" is not permanent: those are retried or kept.
        XCTAssertFalse(MailError.commandFailed("451 4.3.0 Try again later").isPermanentRejection)
        XCTAssertFalse(MailError.maybeSent.isPermanentRejection)
        XCTAssertFalse(MailError.connectionClosed.isPermanentRejection)
        XCTAssertFalse(MailError.authenticationFailed("535 bad").isPermanentRejection)
    }

    /// The connection drops after the whole email went over: it may have been sent, so say so (never "failed").
    func testDropAfterDataIsMaybeSent() async {
        let transport = FakeTransport(greeting: "220 hi\r\n") { line in
            let l = line.uppercased()
            if l.hasPrefix("EHLO") { return "250-x\r\n250 AUTH PLAIN\r\n" }
            if l.hasPrefix("AUTH") { return "235 ok\r\n" }
            if l.hasPrefix("DATA") { return "354 go\r\n" }
            if l.hasSuffix("\r\n.\r\n") { return "" } // connection ends, no answer
            return "250 ok\r\n"
        }
        let client = SMTPClient(transport: transport, security: .tls)
        let m = OutgoingMessage(from: EmailAddress(address: "me@x.com"), to: [EmailAddress(address: "a@b.com")], subject: "x", body: "y")
        do {
            _ = try await client.send(m, username: "me@x.com", password: "pw")
            XCTFail("expected maybeSent")
        } catch let e as MailError {
            XCTAssertEqual(e, .maybeSent)
        } catch { XCTFail("\(error)") }
    }

    func testDraftSaveFailureIsReported() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = DraftStore(directory: dir)
        _ = store.save(Draft(to: "a@b.com"))
        XCTAssertFalse(store.lastSaveFailed)
        try FileManager.default.removeItem(at: dir)
        try Data().write(to: dir) // a file where the folder should be: writes now fail
        _ = store.save(Draft(to: "c@d.com"))
        XCTAssertTrue(store.lastSaveFailed)
    }

    /// The Sent copy was saved but the answer got lost: the retry finds it and doesn't save a second copy.
    func testLostAnswerDoesNotSaveSentCopyTwice() async throws {
        let imap = FakeIMAPServer()
        imap.password = "pw"
        imap.dropAfterNextAppend = true
        let engine = MailEngine { settings in
            guard settings.host.contains("smtp") else { return imap.transport() }
            return FakeTransport(greeting: "220 hi\r\n") { line in
                let l = line.uppercased()
                if l.hasPrefix("EHLO") { return "250-x\r\n250-STARTTLS\r\n250 AUTH PLAIN\r\n" }
                if l.hasPrefix("STARTTLS") { return "220 go\r\n" }
                if l.hasPrefix("AUTH") { return "235 ok\r\n" }
                if l.hasPrefix("DATA") { return "354 go\r\n" }
                if l.hasSuffix("\r\n.\r\n") { return "250 queued\r\n" }
                return "250 ok\r\n"
            }
        }
        let account = MailAccount(provider: .icloud, email: "me@icloud.com", displayName: "Me")
        var roles = MailboxRoles()
        roles.sent = "Sent Messages"
        let m = OutgoingMessage(from: EmailAddress(address: "me@icloud.com"), to: [EmailAddress(address: "a@b.com")], subject: "Hello", body: "Hi")
        let filed = try await engine.send(m, account: account, password: "pw", roles: roles)
        XCTAssertTrue(filed)
        XCTAssertEqual(imap.boxes["Sent Messages"]?.count, 1, "one copy in Sent, not two")
    }
}
