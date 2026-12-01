import XCTest
@testable import MailboxCore

final class PackagesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func mail(_ id: String, from: String, name: String, subject: String, text: String, hoursAgo: Double,
                      folder: MailFolder = .inbox) -> MailMessage {
        MailMessage(id: id, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: id,
                    from: EmailAddress(name: name, address: from), subject: subject,
                    date: now.addingTimeInterval(-hoursAgo * 3600), snippet: text, folder: folder)
    }

    func testShopAndCarrierEmailsBecomeOnePackage() {
        let msgs = [
            mail("1", from: "orders@solesupply.com", name: "Sole Supply", subject: "Thanks for your order #SS-48213",
                 text: "We received your order #SS-48213.", hoursAgo: 72),
            mail("2", from: "ship@solesupply.com", name: "Sole Supply", subject: "Your order has shipped",
                 text: "Order #SS-48213 has shipped with UPS. Tracking number 1Z999AA10123456784. It arrives Thursday.", hoursAgo: 40),
            mail("3", from: "mcinfo@ups.com", name: "UPS", subject: "Out for delivery",
                 text: "Your package 1Z999AA10123456784 is out for delivery today.", hoursAgo: 2),
        ]
        let s = PackageTracker.shipments(in: msgs, now: now)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].store, "Sole Supply")
        XCTAssertEqual(s[0].stage, .outForDelivery)
        XCTAssertEqual(s[0].carrier, .ups)
        XCTAssertEqual(s[0].trackingNumber, "1Z999AA10123456784")
        XCTAssertEqual(s[0].latestMessageID, "3")
        XCTAssertEqual(s[0].statusLine(now: now), "Arrives today")
        XCTAssertEqual(s[0].carrier?.trackingURL("1Z999AA10123456784")?.absoluteString,
                       "https://www.ups.com/track?tracknum=1Z999AA10123456784")
    }

    func testOrderedOnlyAndArrivalDay() {
        let msgs = [
            mail("1", from: "hello@outdoorco.com", name: "Outdoor Co", subject: "Your order has shipped",
                 text: "Good news, it's on its way. Estimated delivery Thursday. FedEx tracking number 771234567890.", hoursAgo: 20),
            mail("2", from: "orders@brighthome.com", name: "Bright Home", subject: "Order confirmed",
                 text: "Thanks for shopping with us.", hoursAgo: 30),
        ]
        let s = PackageTracker.shipments(in: msgs, now: now)
        XCTAssertEqual(s.map(\.store), ["Outdoor Co", "Bright Home"])
        XCTAssertEqual(s[0].carrier, .fedex)
        XCTAssertEqual(s[0].statusLine(now: now), "Arrives Thursday")
        XCTAssertEqual(s[1].stage, .ordered)
    }

    func testDeliveredStaysTwoDaysThenGoes() {
        let fresh = [mail("1", from: "auto@amazon.com", name: "Amazon", subject: "Delivered: your package",
                          text: "Your package was delivered. Left at front door.", hoursAgo: 5)]
        XCTAssertEqual(PackageTracker.shipments(in: fresh, now: now).first?.stage, .delivered)
        let old = [mail("1", from: "auto@amazon.com", name: "Amazon", subject: "Delivered: your package",
                        text: "Your package was delivered.", hoursAgo: 60)]
        XCTAssertTrue(PackageTracker.shipments(in: old, now: now).isEmpty)
    }

    func testIgnoresSpamAndOrdinaryMail() {
        let msgs = [
            mail("1", from: "x@scam.biz", name: "Parcel", subject: "Your package has shipped",
                 text: "Track your package now", hoursAgo: 3, folder: .spam),
            mail("2", from: "maya@hey.com", name: "Maya", subject: "Dinner Thursday?", text: "Are you free?", hoursAgo: 1),
        ]
        XCTAssertTrue(PackageTracker.shipments(in: msgs, now: now).isEmpty)
    }
}

final class NoReplyTests: XCTestCase {
    private func m(_ from: String, replyTo: String? = nil) -> MailMessage {
        MailMessage(id: "1", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "1",
                    from: EmailAddress(name: "", address: from),
                    replyTo: replyTo.map { EmailAddress(name: "", address: $0) },
                    subject: "s", date: Date(), snippet: "")
    }

    func testNoReplyAddresses() {
        XCTAssertTrue(m("donotreply@email.schwab.com").isNoReply)
        XCTAssertTrue(m("no-reply@accounts.google.com").isNoReply)
        XCTAssertTrue(m("noreply@lovable.dev").isNoReply)
        XCTAssertTrue(m("do_not_reply@apple.com").isNoReply)
        XCTAssertTrue(m("orders-noreply@shop.com").isNoReply)
        XCTAssertFalse(m("maya@hey.com").isNoReply)
        XCTAssertFalse(m("support@shop.com").isNoReply)
        // A real Reply-To means replies do reach someone.
        XCTAssertFalse(m("noreply@shop.com", replyTo: "help@shop.com").isNoReply)
    }
}
