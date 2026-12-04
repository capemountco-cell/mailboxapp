import XCTest
@testable import MailboxCore

/// New mail is noticed the moment the server reports it (IMAP IDLE), not on the next minute's check.
final class IdleTests: XCTestCase {
    private let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")

    /// A server that answers sign-in and SELECT, and on IDLE sends `onIdle` (e.g. new mail) and closes IDLE on DONE.
    private func server(capabilities: String, onIdle: String) -> (FakeTransport, () -> [String]) {
        var idleTag = ""
        var log: [String] = []
        let t = FakeTransport(greeting: "* OK [CAPABILITY IMAP4rev1 AUTH=PLAIN \(capabilities)] ready\r\n") { line in
            log.append(line)
            let parts = line.split(separator: " ", maxSplits: 2)
            let tag = parts.first.map(String.init) ?? ""
            let cmd = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines).uppercased() : ""
            if line.hasPrefix("DONE") { return "\(idleTag) OK IDLE terminated\r\n" }
            switch cmd {
            case "IDLE": idleTag = tag; return "+ idling\r\n" + onIdle
            case "SELECT", "EXAMINE": return "* 4 EXISTS\r\n\(tag) OK [READ-ONLY] done\r\n"
            case "LOGOUT": return "* BYE\r\n\(tag) OK bye\r\n"
            default: return "\(tag) OK done\r\n"
            }
        }
        return (t, { log })
    }

    func testNewMailEndsTheWaitRightAway() async throws {
        let (t, log) = server(capabilities: "IDLE", onIdle: "* 5 EXISTS\r\n")
        let engine = MailEngine { _ in t }
        let start = Date()
        let arrived = try await engine.waitForNewMail(account, password: "pw", maxWait: 30)
        XCTAssertEqual(arrived, true)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertEqual(log().filter { $0.hasPrefix("DONE") }.count, 1, "IDLE is ended exactly once")
    }

    func testNothingNewReturnsFalseAfterTheWait() async throws {
        let (t, log) = server(capabilities: "IDLE", onIdle: "")
        let engine = MailEngine { _ in t }
        let arrived = try await engine.waitForNewMail(account, password: "pw", maxWait: 0.2)
        XCTAssertEqual(arrived, false)
        XCTAssertEqual(log().filter { $0.hasPrefix("DONE") }.count, 1)
    }

    func testServerWithoutIdleSaysSo() async throws {
        let (t, _) = server(capabilities: "", onIdle: "")
        let engine = MailEngine { _ in t }
        let arrived = try await engine.waitForNewMail(account, password: "pw", maxWait: 1)
        XCTAssertNil(arrived)
    }

    func testOnlyNewMailLinesCount() {
        XCTAssertTrue(IMAPClient.reportsNewMail("* 12 EXISTS\r\n"))
        XCTAssertFalse(IMAPClient.reportsNewMail("* 1 RECENT"), "EXISTS carries new mail; RECENT can repeat")
        XCTAssertFalse(IMAPClient.reportsNewMail("* 0 RECENT"))
        XCTAssertFalse(IMAPClient.reportsNewMail("* 3 EXPUNGE"))
        XCTAssertFalse(IMAPClient.reportsNewMail("* OK Still here"))
    }
}

/// The live wait must never hang on a dead connection, set off endless checks, or outlive its task.
final class IdleRobustnessTests: XCTestCase {
    private let account = MailAccount(provider: .gmail, email: "me@gmail.com", displayName: "Me")

    /// `answerDone`: whether the server answers DONE (a dead connection doesn't).
    private func server(onIdle: String, answerDone: Bool = true) -> FakeTransport {
        var idleTag = ""
        return FakeTransport(greeting: "* OK [CAPABILITY IMAP4rev1 AUTH=PLAIN IDLE] ready\r\n") { line in
            let parts = line.split(separator: " ", maxSplits: 2)
            let tag = parts.first.map(String.init) ?? ""
            let cmd = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines).uppercased() : ""
            if line.hasPrefix("DONE") { return answerDone ? "\(idleTag) OK IDLE terminated\r\n" : nil }
            switch cmd {
            case "IDLE": idleTag = tag; return "+ idling\r\n" + onIdle
            case "SELECT", "EXAMINE": return "* 4 EXISTS\r\n\(tag) OK [READ-ONLY] done\r\n"
            case "LOGOUT": return "* BYE\r\n\(tag) OK bye\r\n"
            default: return "\(tag) OK done\r\n"
            }
        }
    }

    /// Some servers repeat the folder's count when IDLE starts. That isn't new mail: reading it as new mail
    /// would start a check, a fresh IDLE, the same count again, another check... without end.
    func testRepeatedCountIsNotNewMail() async throws {
        let t = server(onIdle: "* 4 EXISTS\r\n* OK Still here\r\n")
        let arrived = try await MailEngine { _ in t }.waitForNewMail(account, password: "pw", maxWait: 0.3)
        XCTAssertEqual(arrived, false)
    }

    func testHigherCountIsNewMail() async throws {
        let t = server(onIdle: "* 4 EXISTS\r\n* 5 EXISTS\r\n")
        let arrived = try await MailEngine { _ in t }.waitForNewMail(account, password: "pw", maxWait: 30)
        XCTAssertEqual(arrived, true)
    }

    func testArrivalAfterADeletionCounts() {
        var known: Int? = 4
        XCTAssertFalse(IMAPClient.reportsNewMail("* 2 EXPUNGE\r\n", known: &known))
        XCTAssertEqual(known, 3)
        XCTAssertTrue(IMAPClient.reportsNewMail("* 4 EXISTS\r\n", known: &known))
        XCTAssertFalse(IMAPClient.reportsNewMail("* 4 EXISTS\r\n", known: &known))
        XCTAssertFalse(IMAPClient.reportsNewMail("* 3 RECENT\r\n", known: &known), "RECENT alone repeats; EXISTS carries new mail")
    }

    /// The network dropped without the connection noticing: DONE gets no answer. The wait ends within the
    /// grace period instead of at the read timeout (20 minutes on the watch connection).
    func testUnansweredDoneEndsTheWait() async throws {
        let t = server(onIdle: "", answerDone: false)
        let client = IMAPClient(transport: t)
        try await client.connect()
        try await client.login(username: "me", password: "pw")
        let info = try await client.select("INBOX", readOnly: true)
        let start = Date()
        do {
            _ = try await client.idle(maxWait: 0.1, exists: info.exists, doneGrace: 0.2)
            XCTFail("a dead connection can't report a clean end")
        } catch {}
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertTrue(t.closed)
    }

    /// The iPhone app is put away (or the account removed): cancelling the watcher closes its connection at
    /// once, rather than leaving a task blocked on the network that can't see it was cancelled.
    func testCancellingClosesTheConnectionAtOnce() async throws {
        let t = server(onIdle: "")
        let engine = MailEngine { _ in t }
        let account = self.account
        let task = Task { try await engine.waitForNewMail(account, password: "pw", maxWait: 600) }
        try await Task.sleep(nanoseconds: 200_000_000)
        let start = Date()
        task.cancel()
        let result = try? await task.value
        XCTAssertNil(result ?? nil)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertTrue(t.closed)
    }

    /// A connection that breaks mid-check fails at once: no LOGOUT that would wait out the read timeout again
    /// (here the server never answers LOGOUT, so waiting for it would hang).
    func testBrokenCheckClosesWithoutWaitingForLogout() async {
        var log: [String] = []
        var drop: () -> Void = {}
        let t = FakeTransport(greeting: "* OK [CAPABILITY IMAP4rev1 AUTH=PLAIN] ready\r\n") { line in
            log.append(line)
            let parts = line.split(separator: " ", maxSplits: 2)
            let tag = parts.first.map(String.init) ?? ""
            let cmd = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines).uppercased() : ""
            switch cmd {
            case "LIST": drop(); return nil   // the line drops mid-check
            case "LOGOUT": return nil
            default: return "\(tag) OK done\r\n"
            }
        }
        drop = { [weak t] in t?.close() }
        let start = Date()
        do {
            _ = try await MailEngine { _ in t }.verify(account, password: "pw")
            XCTFail("expected an error")
        } catch {}
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertTrue(t.closed)
        XCTAssertFalse(log.contains { $0.uppercased().contains("LOGOUT") })
    }
}
