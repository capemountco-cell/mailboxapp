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
        XCTAssertTrue(IMAPClient.reportsNewMail("* 1 RECENT"))
        XCTAssertFalse(IMAPClient.reportsNewMail("* 0 RECENT"))
        XCTAssertFalse(IMAPClient.reportsNewMail("* 3 EXPUNGE"))
        XCTAssertFalse(IMAPClient.reportsNewMail("* OK Still here"))
    }
}
