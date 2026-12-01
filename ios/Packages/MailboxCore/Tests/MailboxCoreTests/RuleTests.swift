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

final class RulesWinTests: XCTestCase {
    func testServerCannotBounceARuleMatchedIssueToNoise() {
        var msgs = [MailMessage(id: "1", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "<1>",
                                from: EmailAddress(address: "letter@weekly.com"), subject: "Issue 113: Black Friday roundup, 40% off picks",
                                date: Date(), snippet: "", folder: .inbox, category: .everyday)]
        let rule = MailRule(name: "Issues", from: "letter@weekly.com", subject: "Issue", place: .inbox)
        let promo = AssistClient.Result(id: "1", category: .promotion, spam: false, gist: "A roundup of deals.")
        AssistClient.apply([promo], to: &msgs, rules: [rule])
        XCTAssertEqual(msgs[0].folder, .inbox, "the rule placed it; the server can't move it")
        XCTAssertEqual(msgs[0].gist, "A roundup of deals.", "but it can still add a summary")
        // Without the rule, the same result would move it to Noise.
        var plain = msgs
        AssistClient.apply([promo], to: &plain)
        XCTAssertEqual(plain[0].folder, .noise)
    }
}

final class RuleSuggesterTests: XCTestCase {
    func testFindsTheSharedLead() {
        XCTAssertEqual(RuleSuggester.subjectKey(["Issue 113: Black Friday roundup", "Last chance: 40% off", "Issue 112: Where the money went", "Issue 111: Letters"]), "Issue")
        XCTAssertEqual(RuleSuggester.subjectKey(["The Weekly Letter #45", "The Weekly Letter #44", "Sale today"]), "The Weekly Letter")
        XCTAssertEqual(RuleSuggester.subjectKey(["Morning Notes: rain later"]), "Morning Notes")
        XCTAssertEqual(RuleSuggester.subjectKey(["Hello there friend", "Big news"]), "Hello")
    }
}
