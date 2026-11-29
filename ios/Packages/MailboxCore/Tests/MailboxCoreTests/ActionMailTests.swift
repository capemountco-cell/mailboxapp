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
        XCTAssertEqual(category("hello@brand.com", "Arriving today: 40% off everything"), .newsletter)
    }

    func testFakesDoNotCount() {
        let failed = MailHeaders(parsing: "List-Unsubscribe: <https://x>\nAuthentication-Results: mx; dkim=fail; dmarc=fail\n")
        XCTAssertNotEqual(category("dse@docusign-secure.top", "Please DocuSign: invoice", headers: failed), .important)
    }
}
