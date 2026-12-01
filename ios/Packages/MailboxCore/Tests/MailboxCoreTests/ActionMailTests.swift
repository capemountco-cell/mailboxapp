import XCTest
@testable import MailboxCore

final class ActionMailTests: XCTestCase {
    let clean = SpamVerdict(score: 0.05, reasons: [])
    let bulk = MailHeaders(parsing: "List-Unsubscribe: <https://x>\nAuthentication-Results: mx; dkim=pass; dmarc=pass\n")

    private func category(_ from: String, _ subject: String, _ snippet: String = "", headers: MailHeaders? = nil) -> MailCategory {
        Categorizer.categorize(from: EmailAddress(address: from), subject: subject, snippet: snippet,
                               headers: headers ?? bulk, spam: clean, isKnownContact: false, isFlagged: false, toMe: true)
    }

    func testDocumentsToSignAreImportant() {
        XCTAssertEqual(category("dse@docusign.net", "Lease agreement for 12 Elm St"), .important)
        XCTAssertEqual(category("noreply@landlord.com", "Please DocuSign: Lease renewal 2027"), .important)
    }

    func testPackagesArrivingAreImportant() {
        XCTAssertEqual(category("auto-reply@usps.com", "Your package is out for delivery"), .important)
        XCTAssertEqual(category("shipment-tracking@amazon.com", "Delivered: your package was delivered"), .important)
    }

    func testBillsDueAreImportant() {
        XCTAssertEqual(category("billing@utility.com", "Your payment due date is Friday"), .important)
    }

    func testMarketingWithTheSameWordsStaysOut() {
        XCTAssertEqual(category("hello@brand.com", "Arriving today: 40% off everything"), .promotion)
    }

    func testFakesDoNotCount() {
        let failed = MailHeaders(parsing: "List-Unsubscribe: <https://x>\nAuthentication-Results: mx; dkim=fail; dmarc=fail\n")
        XCTAssertNotEqual(category("dse@docusign-secure.top", "Please DocuSign: invoice", headers: failed), .important)
    }
}

final class LoginCodeTests: XCTestCase {
    func testLoginCodesAreRecognised() {
        XCTAssertTrue(Categorizer.isLoginCode(subject: "Your login code is 545090", snippet: "Your verification code is: 545090"))
        XCTAssertTrue(Categorizer.isLoginCode(subject: "Sign in to Lovable", snippet: "731940 is your Lovable verification code."))
        XCTAssertTrue(Categorizer.isLoginCode(subject: "Your one-time code", snippet: "Use 4821 to continue"))
        XCTAssertFalse(Categorizer.isLoginCode(subject: "Black Friday: 40% off", snippet: "Use code SAVE40 at checkout"))
        XCTAssertFalse(Categorizer.isLoginCode(subject: "Dinner Thursday?", snippet: "Room 2026 is booked"))
    }

    func testLoginCodeLandsInTheInboxEvenFromANoReplySender() {
        let pass = MailHeaders(fields: [("authentication-results", "mx.google.com; dkim=pass; spf=pass; dmarc=pass")])
        let c = Categorizer.categorize(from: EmailAddress(name: "Recraft Login", address: "noreply@login.recraft.ai"),
                                       subject: "Your login code is 545090", snippet: "Your verification code is: 545090",
                                       headers: pass, spam: SpamVerdict(score: 0.7, reasons: []),
                                       isKnownContact: false, isFlagged: false, toMe: false)
        XCTAssertEqual(c, .alert)
        XCTAssertEqual(Categorizer.folder(for: c, from: EmailAddress(address: "noreply@login.recraft.ai"), lists: SenderLists()), .inbox)
        // A fake that fails its checks still goes to Spam.
        let fail = MailHeaders(fields: [("authentication-results", "mx.google.com; dkim=fail; spf=fail; dmarc=fail")])
        let fake = Categorizer.categorize(from: EmailAddress(address: "x@bad.top"), subject: "Your login code is 545090", snippet: "",
                                          headers: fail, spam: SpamVerdict(score: 0.95, reasons: ["x"]),
                                          isKnownContact: false, isFlagged: false, toMe: true)
        XCTAssertEqual(fake, .spam)
    }

    func testFilterDoesNotCallACodeEmailSpam() {
        let v = SpamFilter().evaluate(SpamInput(from: EmailAddress(name: "Recraft Login", address: "noreply@login.recraft.ai"),
                                                subject: "Your login code is 545090", body: "Your verification code is: 545090",
                                                headers: MailHeaders(fields: [("authentication-results", "dkim=pass; spf=pass; dmarc=pass")])))
        XCTAssertFalse(v.isSpam, "score \(v.score)")
    }
}
