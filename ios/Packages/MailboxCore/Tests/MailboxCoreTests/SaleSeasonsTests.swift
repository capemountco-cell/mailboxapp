import XCTest
@testable import MailboxCore

final class SaleSeasonsTests: XCTestCase {
    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }

    func testUSBlackFridayAndHoliday() {
        let s = SaleCalendar.seasons(for: .us)
        let cyber = s.first { $0.id == "cyber" }!
        XCTAssertTrue(cyber.contains(d(2026, 11, 20)))
        XCTAssertTrue(cyber.contains(d(2026, 12, 2)))
        XCTAssertFalse(cyber.contains(d(2026, 12, 3)))
        XCTAssertFalse(cyber.contains(d(2026, 11, 19)))
        let holiday = s.first { $0.id == "holiday" }!
        XCTAssertTrue(holiday.contains(d(2026, 12, 3)))
        XCTAssertTrue(holiday.contains(d(2026, 12, 24)))
        XCTAssertFalse(holiday.contains(d(2026, 12, 25)))
        let after = s.first { $0.id == "aftersales" }!
        XCTAssertTrue(after.contains(d(2026, 12, 31)))
        XCTAssertTrue(after.contains(d(2027, 1, 2)))
        XCTAssertFalse(after.contains(d(2027, 1, 3)))
        let line = cyber.dateLine(now: d(2026, 11, 1))  // "Nov 20 – Dec 2" (order follows the device language)
        XCTAssertTrue(line.contains("20") && line.contains("Nov") && line.contains("Dec"), line)
    }

    func testEasterAndActive() {
        XCTAssertEqual(SaleCalendar.easter(2027), d(2027, 3, 28, 0))
        XCTAssertEqual(SaleCalendar.easter(2026), d(2026, 4, 5, 0))
        let onlyDefaults: (SaleSeason) -> Bool = { $0.onByDefault }
        XCTAssertEqual(SaleCalendar.active(at: d(2026, 12, 1), region: .us, isOn: onlyDefaults)?.id, "cyber")
        XCTAssertNil(SaleCalendar.active(at: d(2027, 3, 25), region: .us, isOn: onlyDefaults))
        XCTAssertEqual(SaleCalendar.active(at: d(2027, 3, 25), region: .us, isOn: { _ in true })?.id, "easter")
    }

    func testRegionsHaveTheirOwnDays() {
        XCTAssertTrue(SaleCalendar.seasons(for: .uk).contains { $0.title.contains("Boxing Day") })
        XCTAssertTrue(SaleCalendar.seasons(for: .mx).contains { $0.id == "buenfin" })
        XCTAssertTrue(SaleCalendar.seasons(for: .in).contains { $0.id == "diwali" })
        XCTAssertFalse(SaleCalendar.seasons(for: .us).contains { $0.id == "diwali" })
    }

    func testRuleDuringSaleSeason() {
        UserDefaults.standard.set("us", forKey: SaleCalendar.regionKey)
        var rule = MailRule(name: "Outdoor Co", from: "outdoorco.com", place: .noise)
        rule.during = "any"
        let sale = MailMessage(id: "1", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "1",
                               from: EmailAddress(name: "Outdoor Co", address: "news@outdoorco.com"),
                               subject: "40% off", date: d(2026, 11, 28), snippet: "")
        var quiet = sale
        quiet.date = d(2026, 10, 10)
        XCTAssertTrue(rule.matches(sale))
        XCTAssertFalse(rule.matches(quiet))
        XCTAssertTrue(rule.summary.contains("During sale seasons"))
    }
}

final class SettingsSyncTests: XCTestCase {
    func testRoundTripThroughMessageBody() {
        var lists = SenderLists()
        lists.noiseSenders = ["deals@shop.com"]
        lists.blockedSenders = ["spam@x.biz"]
        var rule = MailRule(name: "Outdoor Co", from: "outdoorco.com", place: .noise)
        rule.during = "any"
        let s = SyncedSettings(updatedAt: Date(timeIntervalSince1970: 1_796_000_000), rules: [rule], senderLists: lists)
        let body = s.messageBody()
        // A mail server may re-wrap or indent lines; the settings still read back.
        let mangled = body.replacingOccurrences(of: "\n", with: "\r\n  ")
        XCTAssertEqual(SyncedSettings.from(body: mangled), s)
        XCTAssertEqual(SyncedSettings.from(body: mangled + "\r\n-- \r\nSent from my phone"), s)
        XCTAssertNil(SyncedSettings.from(body: "Hello"))
    }
}
