import XCTest
@testable import MailboxCore

final class KeyFactsTests: XCTestCase {
    func testSignInCode() {
        XCTAssertEqual(KeyFacts.extract(subject: "Your verification code", text: "Your code is 482913. It expires in 10 minutes."), ["Code 482913"])
        XCTAssertEqual(KeyFacts.extract(subject: "Sign in", text: "731940 is your Lovable verification code."), ["Code 731940"])
        // A year isn't a code.
        XCTAssertEqual(KeyFacts.extract(subject: "Pin your 2026 goals", text: "Pin 2026 to the wall."), [])
    }

    func testBillDue() {
        XCTAssertEqual(KeyFacts.extract(subject: "Your bill is ready", text: "Your balance of $84.20 is due Dec 12."), ["$84.20 due Dec 12"])
        XCTAssertEqual(KeyFacts.extract(subject: "Invoice #1042", text: "Amount due $1,200 by Dec 15."), ["$1,200 due"])
        XCTAssertEqual(KeyFacts.extract(subject: "Statement", text: "Payment due date: January 4. Minimum payment $35.00"), ["$35.00 due Jan 4"])
    }

    func testReceiptTotal() {
        XCTAssertEqual(KeyFacts.extract(subject: "Your Tuesday trip", text: "Thanks for riding. Total $18.45 charged to Visa."), ["Total $18.45"])
    }

    func testDelivery() {
        XCTAssertEqual(KeyFacts.extract(subject: "Your order has shipped", text: "Good news! It arrives Thursday."), ["Arrives Thursday"])
        XCTAssertEqual(KeyFacts.extract(subject: "Out for delivery", text: "Your package is on its way."), ["Out for delivery"])
        XCTAssertEqual(KeyFacts.extract(subject: "Delivered", text: "Your package was delivered at 2:14 PM."), ["Delivered"])
    }

    func testSignBy() {
        XCTAssertEqual(KeyFacts.extract(subject: "Lease renewal — please sign", text: "Please sign by Friday to keep the current rent."), ["Sign by Friday"])
    }

    func testPlainEmailHasNoFacts() {
        XCTAssertEqual(KeyFacts.extract(subject: "Dinner Thursday?", text: "Are you free for dinner? I found a new place."), [])
    }

    func testAtMostThree() {
        let f = KeyFacts.extract(subject: "Order", text: "Code 4821. Please sign by Monday. Arrives Tuesday. Total $20.00")
        XCTAssertEqual(f.count, 3)
    }
}

final class SenderHabitsTests: XCTestCase {
    private func mail(_ from: String, daysAgo: Double, read: Bool = false, flagged: Bool = false, category: MailCategory = .everyday) -> MailMessage {
        MailMessage(id: UUID().uuidString, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "<x>",
                    from: EmailAddress(address: from), subject: "Hi", date: Date().addingTimeInterval(-daysAgo * 86_400),
                    snippet: "", isRead: read, isFlagged: flagged, category: category)
    }

    func testSenderNeverOpenedDriftsAway() {
        let promos = (0..<7).map { mail("deals@shop.com", daysAgo: Double($0) * 4) }
        XCTAssertEqual(SenderHabits.neverOpened(promos, contacts: []), ["deals@shop.com"])
    }

    func testOpeningOnceKeepsTheSender() {
        var promos = (0..<7).map { mail("deals@shop.com", daysAgo: Double($0) * 4) }
        promos[3].isRead = true
        XCTAssertTrue(SenderHabits.neverOpened(promos, contacts: []).isEmpty)
    }

    func testTooFewOrTooRecentDoesNothing() {
        let few = (0..<4).map { mail("a@b.com", daysAgo: Double($0) * 5) }
        let burst = (0..<10).map { mail("a@b.com", daysAgo: Double($0) * 0.5) }
        XCTAssertTrue(SenderHabits.neverOpened(few, contacts: []).isEmpty)
        XCTAssertTrue(SenderHabits.neverOpened(burst, contacts: []).isEmpty)
    }

    func testContactsAlertsAndStarsAreProtected() {
        let mails = (0..<7).map { mail("friend@x.com", daysAgo: Double($0) * 4) }
        XCTAssertTrue(SenderHabits.neverOpened(mails, contacts: ["friend@x.com"]).isEmpty)
        var bank = (0..<7).map { mail("alerts@bank.com", daysAgo: Double($0) * 4) }
        bank[0].category = .alert
        XCTAssertTrue(SenderHabits.neverOpened(bank, contacts: []).isEmpty)
    }
}
