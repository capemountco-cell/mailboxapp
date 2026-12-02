import XCTest
@testable import MailboxCore

/// "I'm still not getting important email": mail Gmail shows in the Inbox must reach Mailbox's Inbox.
final class ImportantMailTests: XCTestCase {
    let gmail = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
    static let gmailPass = "Authentication-Results: mx.google.com;\n dkim=pass header.i=@courtlistener.com header.s=s1;\n spf=pass smtp.mailfrom=courtlistener.com;\n dmarc=pass (p=NONE sp=NONE dis=NONE) header.from=courtlistener.com"

    func build(_ raw: String, account: MailAccount? = nil, folder: MailFolder = .inbox, filter: SpamFilter = SpamFilter(),
               uid: UInt32 = 1) -> MailMessage {
        let (h, b) = MIMEParser.split(raw)
        let fetched = FetchedMessage(uid: uid, flags: [], internalDate: nil, size: raw.count,
                                     header: Data((h + "\n\n").utf8), partialText: Data(b.utf8))
        return MessageBuilder.build(fetched: fetched, account: account ?? gmail, serverMailbox: "INBOX", folder: folder, filter: filter)
    }

    // MARK: Account confirmations (the two CourtListener emails)

    static let courtListenerBody = """
    Hello,

    Thanks for signing up for CourtListener.com! To activate your account, please click this link within five days:

    https://www.courtlistener.com/register/confirm/9f2c1e0b7d/

    If you did not sign up, you can ignore this email.

    Free Law Project | Follow us on Bluesky: https://bsky.app/profile/free.law | Get our newsletter: https://free.law/newsletter/
    """

    func courtListener(_ subject: String, extra: String = "") -> String {
        Samples.message(from: "\"CourtListener\" <noreply@courtlistener.com>", subject: subject, body: Self.courtListenerBody,
                        extraHeaders: Self.gmailPass + (extra.isEmpty ? "" : "\n" + extra))
    }

    func testAccountConfirmationFromANoReplySenderLandsInTheInbox() {
        let first = build(courtListener("Confirm your account on CourtListener.com"))
        XCTAssertEqual(first.folder, .inbox)
        XCTAssertEqual(first.category, .alert)
        XCTAssertFalse(first.isNewSender, "confirmations aren't held for screening")
        let second = build(courtListener("Please confirm your email address"), uid: 2)
        XCTAssertEqual(second.folder, .inbox)
        XCTAssertEqual(second.category, .alert)
    }

    func testAccountConfirmationWithListHeadersStillLandsInTheInbox() {
        let m = build(courtListener("Confirm your account on CourtListener.com",
                                    extra: "List-Unsubscribe: <https://www.courtlistener.com/unsubscribe/x/>\nPrecedence: bulk"))
        XCTAssertEqual(m.folder, .inbox)
        XCTAssertEqual(m.category, .alert)
    }

    func testOtherAccountMailIsRecognised() {
        for (from, subject, body) in [
            ("Notion <notify@mail.notion.so>", "Your sign-in link", "Click the magic link below to log in to Notion."),
            ("Dropbox <no-reply@dropbox.com>", "Reset your password", "Someone asked to reset the password for your account."),
            ("Figma <noreply@figma.com>", "Verify your email address", "Welcome to Figma! Please verify your email to get started."),
            ("Substack <no-reply@substack.com>", "Confirm your subscription", "Tap the button to confirm you want to receive emails."),
        ] {
            let m = build(Samples.message(from: from, subject: subject, body: body,
                                          extraHeaders: "List-Unsubscribe: <https://x.example/u>\n" + Self.gmailPass))
            XCTAssertEqual(m.folder, .inbox, subject)
            XCTAssertEqual(m.category, .alert, subject)
        }
    }

    func testMarketingDressedAsAConfirmationStaysOut() {
        let m = build(Samples.message(from: "Shop <hello@shop.com>", subject: "Confirm your email for 20% off",
                                      body: "Shop now and save.", extraHeaders: "List-Unsubscribe: <https://x.example/u>\n" + Self.gmailPass))
        XCTAssertNotEqual(m.folder, .inbox)
    }

    func testFakeConfirmationThatFailsItsChecksIsNotTrusted() {
        let fail = "Authentication-Results: mx.google.com; dkim=fail; spf=fail; dmarc=fail"
        let m = build(Samples.message(from: "\"PayPal\" <service@paypa1-secure.top>", subject: "Verify your account",
                                      body: "Your account has been suspended. Click here to confirm your identity.", extraHeaders: fail))
        XCTAssertNotEqual(m.category, .alert)
    }

    func testSenderRuleStillWinsOverAConfirmation() {
        var lists = SenderLists()
        lists.set(.noise, for: "noreply@courtlistener.com")
        let m = build(courtListener("Confirm your account on CourtListener.com"), filter: SpamFilter(lists: lists))
        XCTAssertEqual(m.folder, .noise)
    }

    func testServerSortingCannotBuryAConfirmation() {
        var all = [build(courtListener("Confirm your account on CourtListener.com"))]
        let id = all[0].id
        AssistClient.apply([.init(id: id, category: .promotion, spam: false, gist: "Confirm account")], to: &all)
        XCTAssertEqual(all[0].folder, .inbox)
    }

    // MARK: Gmail holding one email in both Inbox and Noise

    func message(_ uid: UInt32, box: String, folder: MailFolder, messageID: String, category: MailCategory = .promotion,
                 from: String = "noreply@courtlistener.com") -> MailMessage {
        MailMessage(id: "acc|\(box)|\(uid)", accountID: "acc", uid: uid, serverMailbox: box, messageID: messageID,
                    from: EmailAddress(address: from), subject: "Confirm", date: Date(), snippet: "",
                    folder: folder, category: category)
    }

    func testInboxWinsWhenGmailHasBothLabels() {
        var roles = MailboxRoles(); roles.noise = "Noise"
        var all = [
            message(10, box: "INBOX", folder: .noise, messageID: "<a@x>"),
            message(55, box: "Noise", folder: .noise, messageID: "<a@x>"),
            message(56, box: "Noise", folder: .noise, messageID: "<b@x>"),
        ]
        let hidden = InboxGuard.preferInbox(&all, accountID: "acc", roles: roles)
        XCTAssertEqual(hidden, ["acc|Noise|55"])
        XCTAssertEqual(all[0].folder, .inbox)
        XCTAssertTrue(all[0].category.belongsInInbox)
        XCTAssertEqual(all[2].folder, .noise, "only in Noise: stays in Noise")
    }

    func testInboxDoesNotWinOverYourOwnNoiseRule() {
        var roles = MailboxRoles(); roles.noise = "Noise"
        var lists = SenderLists(); lists.set(.noise, for: "noreply@courtlistener.com")
        var all = [message(10, box: "INBOX", folder: .noise, messageID: "<a@x>"),
                   message(55, box: "Noise", folder: .noise, messageID: "<a@x>")]
        XCTAssertTrue(InboxGuard.preferInbox(&all, accountID: "acc", roles: roles, lists: lists).isEmpty)
        XCTAssertEqual(all[0].folder, .noise)
    }

    func testMisfiledAccountMailIsRescuedOnce() {
        var all = [
            MailMessage(id: "1", accountID: "acc", uid: 1, serverMailbox: "Noise", messageID: "", from: EmailAddress(address: "noreply@courtlistener.com"),
                        subject: "Confirm your account on CourtListener.com", date: Date(), snippet: "Thanks for signing up",
                        folder: .noise, category: .promotion),
            MailMessage(id: "2", accountID: "acc", uid: 2, serverMailbox: "Noise", messageID: "", from: EmailAddress(address: "deals@shop.com"),
                        subject: "Black Friday", date: Date(), snippet: "40% off", folder: .noise, category: .promotion),
        ]
        let moved = InboxGuard.rescueAccountMail(&all, lists: SenderLists())
        XCTAssertEqual(moved, ["1"])
        XCTAssertEqual(all[0].folder, .inbox)
        XCTAssertEqual(all[0].category, .alert)
        XCTAssertEqual(all[1].folder, .noise)
    }

    // MARK: People's mail sent to Noise or Spam

    func testMailToAnAliasOrForwardingAddressStaysInTheInbox() {
        let raw = """
        From: Dana Lee <dana@lawfirm.com>
        To: me@mydomain.com
        Subject: Documents for Thursday
        Date: Fri, 17 Jul 2026 09:44:25 +0000
        Message-ID: <x1@lawfirm.com>
        \(Self.gmailPass)

        Attached are the documents we discussed.
        """
        let m = build(raw)
        XCTAssertEqual(m.folder, .inbox)
    }

    func testReplyFromASupportAddressStaysInTheInbox() {
        let m = build(Samples.message(from: "Acme Support <support@acme.com>", subject: "Re: Order 1182 arrived damaged",
                                      body: "Hi, sorry about that. We've sent a replacement which ships Monday.",
                                      extraHeaders: "In-Reply-To: <abc@gmail.com>\n" + Self.gmailPass))
        XCTAssertEqual(m.folder, .inbox)
        XCTAssertFalse(m.isBulk)
    }

    func testPersonMentioningAReceiptStaysInTheInbox() {
        let m = build(Samples.message(from: "Sam Ortiz <sam.ortiz@gmail.com>", subject: "Paint for the hallway",
                                      body: "Here is the receipt for the hallway paint, I picked up two gallons.",
                                      extraHeaders: Self.gmailPass))
        XCTAssertEqual(m.folder, .inbox)
        // A shop's own receipt still files as a receipt.
        let shop = Categorizer.categorize(from: EmailAddress(address: "orders@shop.com"), subject: "Your order has shipped", snippet: "",
                                          headers: MailHeaders(), spam: SpamVerdict(score: 0.1, reasons: []),
                                          isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(shop, .receipt)
    }

    func testForwardedMailIsJudgedByYourOwnProvider() {
        // Mail forwarded from another address: an older hop's verdict fails, Gmail's (on top) passes.
        let headers = """
        Authentication-Results: mx.google.com; dkim=pass header.i=@bank.com; spf=softfail smtp.mailfrom=bank.com; dmarc=pass header.from=bank.com
        Authentication-Results: mail.university.edu; spf=fail; dkim=fail; dmarc=fail
        """
        let m = build(Samples.message(from: "Bank <alerts@bank.com>", subject: "Fraud alert on your card ending 1234",
                                      body: "Did you make this purchase?", extraHeaders: headers))
        XCTAssertEqual(m.folder, .inbox)
        XCTAssertEqual(m.category, .alert)
        XCTAssertLessThan(m.spamScore, SpamFilter.spamThreshold)
    }

    func testMailingListSecondSignatureDoesNotCountAgainstIt() {
        let h = MailHeaders(parsing: "Authentication-Results: mx.google.com; dkim=pass header.i=@lists.example.org; dkim=fail header.i=@sender.com; spf=pass\n")
        XCTAssertTrue(Categorizer.authenticated(h))
    }

    func testGmailInboxMailIsNotOverruledAsSpamOnWordsAlone() {
        let raw = Samples.message(from: "Grace Mensah <grace.mensah@gmail.com>", subject: "Congratulations!!",
                                  body: "Congratulations, you're a winner! Kindly click here to see the photos from the award dinner.",
                                  extraHeaders: "Reply-To: grace@church.org\n" + Self.gmailPass.replacingOccurrences(of: "courtlistener.com", with: "gmail.com"))
        // On a server without its own spam filter, the words alone are enough for Spam...
        let other = MailAccount(provider: .other, email: "me@gmail.com", displayName: "Me")
        let plain = build(raw, account: other)
        XCTAssertEqual(plain.folder, .spam, "precondition: the words alone look like spam (\(plain.spamScore))")
        XCTAssertLessThan(plain.spamScore, SpamFilter.overruleInboxThreshold)
        // ...but Gmail already let it into the Inbox, so it isn't overruled.
        XCTAssertNotEqual(build(raw).folder, .spam)
        // A sender you blocked still goes to Spam.
        var lists = SenderLists(); lists.blockedSenders.insert("grace.mensah@gmail.com")
        XCTAssertEqual(build(raw, filter: SpamFilter(lists: lists)).folder, .spam)
    }

    // MARK: Cache and sync

    func testTrimKeepsInboxMailOverABusySpamFolder() {
        let now = Date()
        var all: [MailMessage] = []
        for i in 0..<10 {
            all.append(MailMessage(id: "s\(i)", accountID: "a", uid: UInt32(i), serverMailbox: "Spam", messageID: "",
                                   from: EmailAddress(address: "x@y.z"), subject: "s", date: now.addingTimeInterval(Double(-i)),
                                   snippet: "", folder: .spam))
        }
        all.append(MailMessage(id: "inbox", accountID: "a", uid: 99, serverMailbox: "INBOX", messageID: "",
                               from: EmailAddress(address: "p@q.r"), subject: "old but in the inbox",
                               date: now.addingTimeInterval(-20 * 86_400), snippet: ""))
        let trimmed = InboxGuard.trim(all, limit: 5)
        XCTAssertEqual(trimmed.count, 5)
        XCTAssertTrue(trimmed.contains { $0.id == "inbox" })
    }

    func testRenumberedFolderIsDownloadedAgain() async throws {
        let server = FakeIMAPServer()
        server.boxes["INBOX"] = [.init(uid: 1, raw: Samples.message(from: "A <a@a.com>", subject: "Old", body: "x"), flags: [])]
        let engine = MailEngine { _ in server.transport() }
        let first = try await engine.sync(gmail, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                          known: [:], filter: SpamFilter(), days: 100_000)
        XCTAssertEqual(first.uidValidity, 42)
        var known: [UInt32: MailMessage] = [:]
        for m in first.messages { known[m.uid] = m }
        // The server renumbers the folder: UID 1 is now a different email.
        server.uidValidity = 43
        server.boxes["INBOX"] = [.init(uid: 1, raw: Samples.message(from: "B <b@b.com>", subject: "New", body: "y"), flags: [])]
        let second = try await engine.sync(gmail, password: "app-pass", roles: MailboxRoles(), folder: .inbox,
                                           known: known, filter: SpamFilter(), days: 100_000, knownValidity: first.uidValidity)
        XCTAssertEqual(second.messages.map(\.subject), ["New"])
        XCTAssertEqual(second.uidValidity, 43)
    }
}
