import XCTest
@testable import MailboxCore

/// A reply to an email you sent never ends up in Spam or Noise just because the filter disliked its wording.
final class ReplyGuardTests: XCTestCase {
    private let account = MailAccount(provider: .other, email: "me@mydomain.com", displayName: "Me")

    private func incoming(_ extra: String, uid: UInt32, from: String = "New Person <new@elsewhere.com>") -> MailMessage {
        let raw = """
        From: \(from)\r
        To: me@mydomain.com\r
        Subject: CONGRATULATIONS YOU HAVE WON, CLAIM YOUR GIFT CARD!!\r
        Message-ID: <reply\(uid)@elsewhere.com>\r
        \(extra)Content-Type: text/plain\r
        \r
        Click here, act now, limited time, guaranteed.\r
        """
        let (h, b) = MIMEParser.split(raw.replacingOccurrences(of: "\r\n", with: "\n"))
        let fetched = FetchedMessage(uid: uid, flags: [], size: 400, header: Data((h + "\n\n").utf8), partialText: Data(b.utf8))
        return MessageBuilder.build(fetched: fetched, account: account, serverMailbox: "INBOX", folder: .inbox, filter: SpamFilter())
    }

    func testReplyToMyEmailComesBackToTheInbox() {
        let reply = incoming("In-Reply-To: <mine@mydomain.com>\r\n", uid: 1)
        XCTAssertTrue(reply.references.contains("<mine@mydomain.com>"), "In-Reply-To is recorded")
        XCTAssertNotEqual(reply.folder, .inbox, "the wording alone sorts it out of the Inbox")
        let stranger = incoming("", uid: 2)
        var lists = SenderLists()
        let blocked = incoming("In-Reply-To: <mine@mydomain.com>\r\n", uid: 3, from: "Blocked <bad@spam.com>")
        lists.set(.block, for: "bad@spam.com")
        let old = incoming("References: <mine@mydomain.com>\r\n", uid: 4)   // not new this check: left as it is
        var messages = [reply, stranger, blocked, old]

        let moved = InboxGuard.rescueReplies(&messages, arrived: [reply.id, stranger.id, blocked.id],
                                             sentMessageIDs: ["<mine@mydomain.com>"], inboxes: ["INBOX"], lists: lists)
        XCTAssertEqual(moved, [reply.id])
        XCTAssertEqual(messages[0].folder, .inbox)
        XCTAssertTrue(messages[0].spamReasons.isEmpty)
        XCTAssertNotEqual(messages[1].folder, .inbox, "an email that answers nothing you sent is judged as before")
        XCTAssertNotEqual(messages[2].folder, .inbox, "a sender you blocked stays blocked")
        XCTAssertEqual(messages[3].folder, old.folder)
    }
}
