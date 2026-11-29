import XCTest
@testable import MailboxCore

final class RuleTests: XCTestCase {
    private func mail(from: String, name: String = "", subject: String, attachments: Bool = false) -> MailMessage {
        MailMessage(id: UUID().uuidString, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "",
                    from: EmailAddress(name: name, address: from), subject: subject, date: Date(),
                    snippet: "", hasAttachments: attachments)
    }

    func testSenderDomainAndNameMatching() {
        let domain = MailRule(name: "News", from: "@substack.com", place: .noise)
        XCTAssertTrue(domain.matches(mail(from: "writer@substack.com", subject: "Hi")))
        XCTAssertTrue(domain.matches(mail(from: "a@mail.substack.com", subject: "Hi")))
        XCTAssertFalse(domain.matches(mail(from: "a@notsubstack.com", subject: "Hi")))
        let byName = MailRule(name: "Boss", from: "jamie", important: true)
        XCTAssertTrue(byName.matches(mail(from: "j@work.com", name: "Jamie Lee", subject: "Q3")))
    }

    func testSubjectAndAttachmentConditions() {
        let r = MailRule(name: "Receipts", subject: "receipt", attachment: .with, place: .archive)
        XCTAssertTrue(r.matches(mail(from: "x@shop.com", subject: "Your Receipt #42", attachments: true)))
        XCTAssertFalse(r.matches(mail(from: "x@shop.com", subject: "Your Receipt #42", attachments: false)))
        XCTAssertFalse(r.matches(mail(from: "x@shop.com", subject: "Order shipped", attachments: true)))
    }

    func testRuleWithoutConditionNeverMatches() {
        let empty = MailRule(name: "Oops", place: .trash)
        XCTAssertFalse(empty.hasCondition)
        XCTAssertFalse(empty.matches(mail(from: "anyone@x.com", subject: "Anything")))
    }

    func testPausedRuleDoesNothing() {
        var r = MailRule(name: "Old", from: "@oldco.com", place: .trash)
        r.enabled = false
        XCTAssertNil(RuleEngine.evaluate([r], for: mail(from: "a@oldco.com", subject: "Hi")))
    }

    func testStopOthersAndCombining() {
        let first = MailRule(name: "Mute", from: "@shop.com", notify: .never, stopOthers: false)
        let second = MailRule(name: "Noise", subject: "sale", place: .noise, markRead: true)
        let third = MailRule(name: "Trash", from: "@shop.com", place: .trash)
        let out = RuleEngine.evaluate([first, second, third], for: mail(from: "deals@shop.com", subject: "Big sale"))
        XCTAssertEqual(out?.notify, .never)
        XCTAssertEqual(out?.place, .noise)  // second rule stops before the third
        XCTAssertEqual(out?.markRead, true)
        XCTAssertEqual(out?.matched.count, 2)
    }

    func testRuleFromEmail() {
        let m = mail(from: "Deals@ShopDaily.com", name: "Shop Daily", subject: "Your weekly picks")
        XCTAssertEqual(MailRule.from(m, basis: .sender).from, "deals@shopdaily.com")
        XCTAssertEqual(MailRule.from(m, basis: .subject).subject, "Your weekly picks")
        let both = MailRule.from(m, basis: .both)
        XCTAssertEqual(both.from, "deals@shopdaily.com")
        XCTAssertEqual(both.subject, "Your weekly picks")
    }

    func testSummary() {
        let r = MailRule(name: "News", from: "@substack.com", place: .noise, markRead: true, notify: .never)
        XCTAssertEqual(r.summary, "From @substack.com → Noise, mark read, don’t notify")
    }
}

final class RuleNotifyTests: XCTestCase {
    func testMutedAndForcedNotifications() {
        let now = Date()
        func m(_ id: String, _ cat: MailCategory) -> MailMessage {
            MailMessage(id: id, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "",
                        from: EmailAddress(address: "x@y.com"), subject: "s", date: now, snippet: "", category: cat)
        }
        let list = [m("imp", .important), m("day", .everyday)]
        let usual = NotificationPlanner.worthNotifying(list, alreadyNotified: [], previousSync: now, now: now)
        XCTAssertEqual(usual.map(\.id), ["imp"])
        let ruled = NotificationPlanner.worthNotifying(list, alreadyNotified: [], previousSync: now, now: now,
                                                       muted: ["imp"], forced: ["day"])
        XCTAssertEqual(ruled.map(\.id), ["day"])
    }
}
