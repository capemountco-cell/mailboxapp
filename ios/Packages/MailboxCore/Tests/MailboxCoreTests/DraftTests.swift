import XCTest
@testable import MailboxCore

final class DraftTests: XCTestCase {
    func tempStore() -> DraftStore {
        DraftStore(directory: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("drafts-\(UUID().uuidString)"))
    }

    func testEveryChangeIsSavedAndSurvivesARestart() {
        let store = tempStore()
        var d = Draft(to: "jordan@reyes.com", subject: "Re: Lease renewal")
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        for (i, word) in ["Hi", "Hi Jordan,", "Hi Jordan, thanks"].enumerated() {
            d.body = word
            d = store.save(d, now: t0.addingTimeInterval(Double(i)))
        }
        // A brand-new store on the same folder = the app launched again.
        let reopened = DraftStore(directory: store.directory)
        XCTAssertEqual(reopened.load(d.id)?.body, "Hi Jordan, thanks")
        XCTAssertEqual(reopened.all().map(\.id), [d.id])
    }

    func testChangingOnlyTheRecipientStillNeedsUploading() {
        let store = tempStore()
        var d = Draft(to: "a@b.com", subject: "Hello")
        d.body = "Hi"
        d = store.save(d, now: Date(timeIntervalSince1970: 1_000))
        d.serverSyncedAt = Date(timeIntervalSince1970: 1_001)
        d = store.save(d, now: Date(timeIntervalSince1970: 1_001))
        XCTAssertFalse(d.needsServerSync)
        d.to = "c@d.com"
        d = store.save(d, now: Date(timeIntervalSince1970: 1_005))
        XCTAssertTrue(d.needsServerSync)
    }

    func testCrashRecoveryReopensTheOpenDraft() {
        let store = tempStore()
        var d = Draft(to: "a@b.com", subject: "Hello")
        store.markOpen(d.id)
        d.body = "Something important"
        d.cursor = 19
        store.save(d)
        // App dies here: markClosed never runs.
        let afterCrash = DraftStore(directory: store.directory)
        let recovered = afterCrash.draftToRecover()
        XCTAssertEqual(recovered?.body, "Something important")
        XCTAssertEqual(recovered?.cursor, 19)

        // A normal close clears the marker, so nothing pops up next time.
        afterCrash.markClosed(d.id)
        XCTAssertNil(afterCrash.draftToRecover())
        XCTAssertNotNil(afterCrash.load(d.id), "closing keeps the draft; only sending removes it")
    }

    func testBlankDraftsAreNotRecoveredOrListed() {
        let store = tempStore()
        let d = Draft()
        store.markOpen(d.id)
        store.save(d)
        XCTAssertNil(store.draftToRecover())
        XCTAssertTrue(store.all().isEmpty)
    }

    func testVersionsOnePerPauseCappedAtTwenty() {
        let store = tempStore()
        var d = Draft(subject: "Notes")
        var t = Date(timeIntervalSince1970: 2_000_000)
        // Quick typing within 30 seconds updates one version.
        for i in 0..<5 { d.body = String(repeating: "a", count: i + 1); d = store.save(d, now: t); t += 2 }
        XCTAssertEqual(d.versions.count, 1)
        XCTAssertEqual(d.versions.last?.body, "aaaaa")
        // Pauses of 30+ seconds start new versions.
        for i in 0..<30 { t += 31; d.body += " pause\(i)"; d = store.save(d, now: t) }
        XCTAssertEqual(d.versions.count, DraftStore.maxVersions)
        XCTAssertTrue(d.versions.last!.body.hasSuffix("pause29"))
        // Restoring an earlier version is just using its text.
        let earlier = d.versions[d.versions.count - 3]
        XCTAssertNotEqual(earlier.body, d.body)
    }

    func testDeleteAfterSend() {
        let store = tempStore()
        var d = Draft(to: "x@y.com", body: "Bye")
        store.markOpen(d.id)
        d = store.save(d)
        store.delete(d.id)
        XCTAssertNil(store.load(d.id))
        XCTAssertNil(store.draftToRecover())
    }

    func testSavingIsAtomicNoTempFilesLeftBehind() {
        let store = tempStore()
        var d = Draft(body: "x")
        for i in 0..<50 { d.body += "\(i)"; store.save(d) }
        let files = try! FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".json") }.count, 1)
        XCTAssertTrue(files.allSatisfy { $0.hasSuffix(".json") || $0.hasSuffix(".marker") }, "unexpected files: \(files)")
    }

    func testServerDraftCopyIsReplacedNotDuplicated() async throws {
        XCTAssertEqual(IMAPParse.appendUID("M004 OK [APPENDUID 42 1201] done"), 1201)
        let server = FakeIMAPServer()
        server.boxes["[Gmail]/Drafts"] = []
        let engine = MailEngine { _ in server.transport() }
        let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")
        var roles = MailboxRoles(); roles.drafts = "[Gmail]/Drafts"

        var d = Draft(to: "jordan@reyes.com", subject: "Re: Lease", body: "First version")
        let first = try await engine.saveDraftToServer(d, account: account, password: "app-pass", roles: roles)
        d.serverMailbox = first.mailbox; d.serverUID = first.uid
        XCTAssertEqual(server.boxes["[Gmail]/Drafts"]?.count, 1)
        XCTAssertTrue(server.boxes["[Gmail]/Drafts"]?.first?.flags.contains("\\Draft") ?? false)

        d.body = "Second version, longer"
        let second = try await engine.saveDraftToServer(d, account: account, password: "app-pass", roles: roles)
        XCTAssertNotEqual(second.uid, first.uid)
        XCTAssertEqual(server.boxes["[Gmail]/Drafts"]?.count, 1, "old copy replaced")
        let raw = server.boxes["[Gmail]/Drafts"]?.first?.raw ?? ""
        XCTAssertEqual(MIMEParser.extractBody(from: raw).plainText, "Second version, longer")

        d.serverUID = second.uid
        try await engine.deleteDraftFromServer(d, account: account, password: "app-pass")
        XCTAssertEqual(server.boxes["[Gmail]/Drafts"]?.count, 0)
    }

    func testSendLaterChoices() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        // Sunday Nov 29 2026, 2:27 PM
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 14, minute: 27))!
        let fmt: (Date) -> DateComponents = { cal.dateComponents([.month, .day, .hour, .weekday], from: $0) }
        XCTAssertEqual(fmt(SendLaterOption.tomorrowMorning.date(from: now, calendar: cal)).day, 30)
        XCTAssertEqual(fmt(SendLaterOption.tomorrowMorning.date(from: now, calendar: cal)).hour, 8)
        XCTAssertEqual(fmt(SendLaterOption.tomorrowAfternoon.date(from: now, calendar: cal)).hour, 13)
        let monday = fmt(SendLaterOption.mondayMorning.date(from: now, calendar: cal))
        XCTAssertEqual(monday.weekday, 2)
        XCTAssertEqual(monday.day, 30)
    }

    func testScheduledDraftsComeDueAndSurviveARestart() {
        let store = tempStore()
        var d = Draft(to: "maya@studio.co", subject: "Notes")
        d.body = "Here you go"
        d.sendAt = Date(timeIntervalSince1970: 2_000)
        store.save(d, now: Date(timeIntervalSince1970: 1_000))
        let reopened = DraftStore(directory: store.directory)
        XCTAssertTrue(reopened.dueToSend(now: Date(timeIntervalSince1970: 1_500)).isEmpty)
        XCTAssertEqual(reopened.dueToSend(now: Date(timeIntervalSince1970: 2_001)).map(\.id), [d.id])
    }

    /// Two scheduled emails come due together. While the first is going out, the second is unscheduled,
    /// edited or already sent: it must not go out from the old list as it was.
    func testAScheduledEmailIsLookedUpAgainBeforeItsTurn() {
        let store = tempStore()
        let now = Date(timeIntervalSince1970: 3_000)
        var a = Draft(to: "a@x.co", subject: "A"); a.body = "a"; a.sendAt = Date(timeIntervalSince1970: 2_000)
        var b = Draft(to: "b@x.co", subject: "B"); b.body = "b"; b.sendAt = Date(timeIntervalSince1970: 2_000)
        var c = Draft(to: "c@x.co", subject: "C"); c.body = "c"; c.sendAt = Date(timeIntervalSince1970: 2_000)
        store.save(a, now: now); store.save(b, now: now); store.save(c, now: now)
        let list = store.dueToSend(now: now)
        XCTAssertEqual(Set(list.map(\.id)), [a.id, b.id, c.id])
        // Meanwhile: A was sent by another check, B unscheduled, C edited.
        store.delete(a.id)
        b.sendAt = nil; store.save(b, now: now)
        c.body = "c, corrected"; store.save(c, now: now)
        XCTAssertNil(store.stillDue(a.id, now: now))
        XCTAssertNil(store.stillDue(b.id, now: now))
        XCTAssertEqual(store.stillDue(c.id, now: now)?.body, "c, corrected")
        // Rescheduled for later: not due yet.
        c.sendAt = Date(timeIntervalSince1970: 9_000); store.save(c, now: now)
        XCTAssertNil(store.stillDue(c.id, now: now))
    }
}
