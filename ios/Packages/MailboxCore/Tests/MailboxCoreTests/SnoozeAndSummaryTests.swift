import XCTest
@testable import MailboxCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class SnoozeAndSummaryTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testSnoozeTimes() {
        // Wednesday 25 Nov 2026, 10:00.
        let now = date(2026, 11, 25, 10)
        XCTAssertEqual(SnoozeOption.laterToday.wakeDate(from: now, calendar: calendar), date(2026, 11, 25, 13))
        XCTAssertEqual(SnoozeOption.thisEvening.wakeDate(from: now, calendar: calendar), date(2026, 11, 25, 18))
        XCTAssertEqual(SnoozeOption.tomorrow.wakeDate(from: now, calendar: calendar), date(2026, 11, 26, 8))
        XCTAssertEqual(SnoozeOption.thisWeekend.wakeDate(from: now, calendar: calendar), date(2026, 11, 28, 9))
        XCTAssertEqual(SnoozeOption.nextWeek.wakeDate(from: now, calendar: calendar), date(2026, 11, 30, 8))
        XCTAssertEqual(SnoozeOption.inAMonth.wakeDate(from: now, calendar: calendar), date(2026, 12, 25, 8))
        // Evening already passed → tomorrow evening.
        XCTAssertEqual(SnoozeOption.thisEvening.wakeDate(from: date(2026, 11, 25, 20), calendar: calendar), date(2026, 11, 26, 18))
    }

    func sample(_ id: String, folder: MailFolder, category: MailCategory, read: Bool = false, date: Date, until: Date? = nil) -> MailMessage {
        MailMessage(id: id, accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "", from: EmailAddress(address: "x@y.com"),
                    subject: id, date: date, snippet: "", isRead: read, folder: folder, category: category, snoozedUntil: until)
    }

    func testSummaryAndWake() {
        let now = date(2026, 11, 25, 10)
        var messages = [
            sample("a", folder: .inbox, category: .important, date: now),
            sample("b", folder: .inbox, category: .newsletter, date: now),
            sample("c", folder: .inbox, category: .everyday, read: true, date: now),
            sample("d", folder: .spam, category: .spam, date: now),
            sample("e", folder: .later, category: .everyday, date: now, until: date(2026, 11, 25, 9)),
            sample("f", folder: .later, category: .everyday, date: now, until: date(2026, 11, 27, 9)),
        ]
        let s = InboxSummary.make(from: messages, now: now, calendar: calendar)
        XCTAssertEqual(s.unread, 2)
        XCTAssertEqual(s.important, 1)
        XCTAssertEqual(s.spamCaughtToday, 1)
        XCTAssertEqual(s.snoozed, 2)
        XCTAssertEqual(s.headline, "1 email needs you")
        let woken = SnoozeEngine.wake(&messages, now: now)
        XCTAssertEqual(woken.map(\.id), ["e"])
        XCTAssertEqual(messages.first { $0.id == "e" }?.folder, .inbox)
    }

    func testAssistApplyOnlyOverridesWhenUnsure() {
        var messages = [
            MailMessage(id: "sure", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "", from: EmailAddress(address: "a@b.com"), subject: "", date: Date(), snippet: "", spamScore: 0.1),
            MailMessage(id: "unsure", accountID: "a", uid: 2, serverMailbox: "INBOX", messageID: "", from: EmailAddress(address: "a@b.com"), subject: "", date: Date(), snippet: "", spamScore: 0.6),
        ]
        AssistClient.apply([
            .init(id: "sure", category: .spam, spam: true, gist: "Promo"),
            .init(id: "unsure", category: .spam, spam: true, gist: "Fake prize"),
        ], to: &messages)
        XCTAssertEqual(messages[0].folder, .inbox)
        XCTAssertEqual(messages[0].gist, "Promo")
        XCTAssertEqual(messages[1].folder, .spam)
    }

    func testAssistClientFailsQuietly() async {
        let client = AssistClient(perform: { _ in throw URLError(.notConnectedToInternet) })
        let m = MailMessage(id: "1", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "", from: EmailAddress(address: "a@b.com"), subject: "s", date: Date(), snippet: "x")
        let r = await client.triage([m])
        XCTAssertNil(r)
    }

    func testAssistClientParsesResults() async {
        let client = AssistClient(perform: { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-Mailbox-Client"), "1")
            let body = #"{"ok":true,"results":[{"id":"1","category":"receipt","spam":false,"gist":"Your order shipped"}]}"#
            return (Data(body.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        let m = MailMessage(id: "1", accountID: "a", uid: 1, serverMailbox: "INBOX", messageID: "", from: EmailAddress(address: "a@b.com"), subject: "s", date: Date(), snippet: "x")
        let r = await client.triage([m])
        XCTAssertEqual(r?.first?.category, .receipt)
        XCTAssertEqual(r?.first?.gist, "Your order shipped")
    }

    func testSnapshotRoundTrip() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".json")
        let store = SnapshotStore(url: url)
        var snap = MailboxSnapshot()
        snap.accounts = [MailAccount(provider: .icloud, email: "me@icloud.com", displayName: "Me")]
        snap.senderLists.contacts = ["a@b.com"]
        try store.save(snap)
        XCTAssertEqual(store.load(), snap)
    }

    /// A snoozed email that wakes stays unread even though the server still says "read" until it hears otherwise.
    func testWokenEmailStaysUnreadThroughSync() {
        var woken: Set<String> = ["a"]
        // The server hasn't caught up yet: keep it unread.
        XCTAssertFalse(SnoozeEngine.syncedIsRead(id: "a", local: false, server: true, wokenUnread: &woken))
        XCTAssertEqual(woken, ["a"])
        // The server now says unread too: settled.
        XCTAssertFalse(SnoozeEngine.syncedIsRead(id: "a", local: false, server: false, wokenUnread: &woken))
        XCTAssertTrue(woken.isEmpty)
        // Afterwards (and for any other email) the server's flag wins as before, e.g. read on another device.
        XCTAssertTrue(SnoozeEngine.syncedIsRead(id: "a", local: false, server: true, wokenUnread: &woken))
        XCTAssertTrue(SnoozeEngine.syncedIsRead(id: "b", local: false, server: true, wokenUnread: &woken))
        XCTAssertFalse(SnoozeEngine.syncedIsRead(id: "b", local: true, server: false, wokenUnread: &woken))
    }
}
