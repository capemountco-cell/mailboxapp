import XCTest
@testable import MailboxCore

final class SpamAndSortingTests: XCTestCase {
    let filter = SpamFilter()

    func testPhishingIsCaughtWithReasons() {
        let v = filter.evaluate(SpamInput(
            from: EmailAddress(name: "Apple Support", address: "help@apple-id-verify.top"),
            subject: "Your account has been suspended",
            body: "Unusual sign-in activity. Click here to verify your account: http://203.0.113.9/id",
            headers: MailHeaders(parsing: "Authentication-Results: mx; spf=fail; dkim=none; dmarc=fail\n")))
        XCTAssertTrue(v.isSpam, "score \(v.score)")
        XCTAssertTrue(v.reasons.contains { $0.contains("Apple") })
    }

    func testNormalPersonalMailIsClean() {
        let v = filter.evaluate(SpamInput(
            from: EmailAddress(name: "Mom", address: "mom@gmail.com"),
            subject: "Sunday dinner",
            body: "Hi honey, dinner is at six on Sunday. Can you bring dessert?",
            headers: MailHeaders(parsing: "Authentication-Results: mx; spf=pass; dkim=pass; dmarc=pass\n")))
        XCTAssertFalse(v.isSpam)
        XCTAssertLessThan(v.score, SpamFilter.uncertainLow)
    }

    func testLegitNewsletterIsNotSpam() {
        let v = filter.evaluate(SpamInput(
            from: EmailAddress(name: "The Verge", address: "newsletter@theverge.com"),
            subject: "Today's top stories",
            body: "Here are today's top stories in technology and science.",
            headers: MailHeaders(parsing: "List-Unsubscribe: <https://x>\nAuthentication-Results: mx; dkim=pass; dmarc=pass\n")))
        XCTAssertFalse(v.isSpam)
    }

    func testLearningFromUserAndSenderLists() {
        var f = SpamFilter()
        let msg = MailMessage(id: "1", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "",
                              from: EmailAddress(address: "deals@shouty-store.biz"), subject: "Mega flash sale",
                              date: Date(), snippet: "Mega flash sale on everything today only")
        f.learn(msg, isSpam: true)
        XCTAssertTrue(f.lists.isBlocked(msg.from))
        XCTAssertTrue(f.evaluate(SpamInput(from: msg.from, subject: "Another", body: "hello")).isSpam)
        // Similar wording from someone else now leans spammy.
        let similar = f.evaluate(SpamInput(from: EmailAddress(address: "x@other-shop.biz"), subject: "Mega flash sale", body: "Mega flash sale on everything today only"))
        let fresh = SpamFilter().evaluate(SpamInput(from: EmailAddress(address: "x@other-shop.biz"), subject: "Mega flash sale", body: "Mega flash sale on everything today only"))
        XCTAssertGreaterThan(similar.score, fresh.score)
        // Changing your mind unblocks.
        f.learn(msg, isSpam: false)
        XCTAssertFalse(f.lists.isBlocked(msg.from))
        XCTAssertTrue(f.lists.isAllowed(msg.from))
    }

    func testContactsAreTrusted() {
        var lists = SenderLists()
        lists.contacts.insert("friend@weird.biz")
        let f = SpamFilter(lists: lists)
        let v = f.evaluate(SpamInput(from: EmailAddress(address: "friend@weird.biz"), subject: "YOU HAVE WON A GIFT CARD!!!", body: "lol click here"))
        XCTAssertFalse(v.isSpam)
    }

    func testCategories() {
        let clean = SpamVerdict(score: 0.1, reasons: [])
        let receipt = Categorizer.categorize(from: EmailAddress(address: "orders@shop.com"), subject: "Your order has shipped", snippet: "", headers: MailHeaders(), spam: clean, isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(receipt, .receipt)
        let news = Categorizer.categorize(from: EmailAddress(address: "hello@brand.com"), subject: "New arrivals", snippet: "", headers: MailHeaders(), spam: clean, isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(news, .promotion, "a sale is a promotion, not a newsletter")
        let essay = Categorizer.categorize(from: EmailAddress(address: "daily@inspirationdaily.com"), subject: "Your daily quote", snippet: "Courage follows action.", headers: MailHeaders(fields: [("list-unsubscribe", "<https://x.example/u>")]), spam: clean, isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(essay, .newsletter)
        XCTAssertEqual(Categorizer.folder(for: .newsletter, from: EmailAddress(address: "daily@inspirationdaily.com"), lists: SenderLists()), .newsletters)
        XCTAssertEqual(Categorizer.folder(for: .promotion, from: EmailAddress(address: "hello@brand.com"), lists: SenderLists()), .noise)
        let personal = Categorizer.categorize(from: EmailAddress(address: "sam@work.com"), subject: "Quick question", snippet: "Can you send the deck?", headers: MailHeaders(), spam: clean, isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(personal, .important)
        let everyday = Categorizer.categorize(from: EmailAddress(address: "sam@work.com"), subject: "FYI", snippet: "Notes attached.", headers: MailHeaders(), spam: clean, isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(everyday, .everyday)
    }

    func testProviderDetection() {
        XCTAssertEqual(MailProvider.detect(email: "a@gmail.com"), .gmail)
        XCTAssertEqual(MailProvider.detect(email: "a@me.com"), .icloud)
        XCTAssertEqual(MailProvider.detect(email: "a@yahoo.co.uk"), .yahoo)
        XCTAssertEqual(MailProvider.detect(email: "a@company.com"), .other)
        XCTAssertEqual(MailProvider.icloud.smtp?.security, .startTLS)
    }
}

final class BrandTests: XCTestCase {
    func testBrandImpersonation() {
        XCTAssertEqual(SpamFilter.impersonatedBrand(name: "apple support", domain: "apple-id-verify.top"), "apple")
        XCTAssertNil(SpamFilter.impersonatedBrand(name: "apple", domain: "email.apple.com"))
        XCTAssertNil(SpamFilter.impersonatedBrand(name: "google groups", domain: "googlegroups.com".replacingOccurrences(of: "googlegroups", with: "google")))
        XCTAssertNil(SpamFilter.impersonatedBrand(name: "my groups", domain: "random.org"))
        XCTAssertEqual(SpamFilter.rootLabel("news.bbc.co.uk"), "bbc")
    }
}
