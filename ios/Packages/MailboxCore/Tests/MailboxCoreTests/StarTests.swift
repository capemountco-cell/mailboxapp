import XCTest
@testable import MailboxCore

final class StarTests: XCTestCase {
    func testUnstarredEmailGoesBackToItsOwnLabel() {
        let m = MailMessage(id: "q", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "<q@x>",
                            from: EmailAddress(name: "QuiverAI", address: "billing@quiver.ai"),
                            subject: "Your QuiverAI subscription payment failed", date: Date(),
                            snippet: "We couldn't collect your payment.", isRead: true, folder: .inbox,
                            hasAttachments: false, attachments: nil, searchText: nil)
        XCTAssertEqual(Categorizer.categoryIgnoringStar(m, isKnownContact: false), .alert,
                       "a failed payment is an alert once the star comes off")
    }

    func testOldSnapshotsWithoutTheNewFieldStillLoad() throws {
        let m = MailMessage(id: "q", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "<q@x>",
                            from: EmailAddress(name: "A", address: "a@b.c"), subject: "Hi", date: Date(),
                            snippet: "", isRead: true, folder: .inbox, hasAttachments: false, attachments: nil, searchText: nil)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as! [String: Any]
        json.removeValue(forKey: "categoryBeforeStar")
        let back = try JSONDecoder().decode(MailMessage.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(back.categoryBeforeStar)
    }
}
