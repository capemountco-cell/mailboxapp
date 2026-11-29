import Foundation
@testable import MailboxCore

/// A scripted in-memory mail server. `respond` gets each line the client sends
/// and returns what the server should send back.
final class FakeTransport: MailTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var outgoing: [Data] = []
    private var waiters: [CheckedContinuation<Data, Error>] = []
    private(set) var sent: [String] = []
    private(set) var tlsStarted = false
    var respond: (String) -> String?
    let greeting: String

    init(greeting: String, respond: @escaping (String) -> String?) {
        self.greeting = greeting
        self.respond = respond
    }

    func open() async throws { push(Data(greeting.utf8)) }
    func startTLS() async throws { tlsStarted = true }

    func send(_ data: Data) async throws {
        let text = String(decoding: data, as: UTF8.self)
        lock.lock(); sent.append(text); lock.unlock()
        if let reply = respond(text) { push(Data(reply.utf8)) }
    }

    func receive() async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            lock.lock()
            if !outgoing.isEmpty {
                let d = outgoing.removeFirst()
                lock.unlock()
                cont.resume(returning: d)
            } else {
                waiters.append(cont)
                lock.unlock()
            }
        }
    }

    func close() {}

    private func push(_ data: Data) {
        lock.lock()
        if !waiters.isEmpty {
            let w = waiters.removeFirst()
            lock.unlock()
            w.resume(returning: data)
        } else {
            outgoing.append(data)
            lock.unlock()
        }
    }
}

/// Minimal IMAP behaviour over a small mailbox.
final class FakeIMAPServer: @unchecked Sendable {
    struct Stored { var uid: UInt32; var raw: String; var flags: [String] }
    var boxes: [String: [Stored]] = [:]
    var selected = "INBOX"
    var password = "app-pass"
    var commands: [String] = []

    func transport() -> FakeTransport {
        FakeTransport(greeting: "* OK [CAPABILITY IMAP4rev1 AUTH=PLAIN SASL-IR MOVE UIDPLUS] Fake ready\r\n") { [unowned self] line in
            self.handle(line)
        }
    }

    func handle(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .newlines)
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let tag = parts[0], cmd = parts[1]
        commands.append(cmd)
        let upper = cmd.uppercased()
        if upper.hasPrefix("AUTHENTICATE PLAIN") {
            let token = cmd.split(separator: " ").last.map(String.init) ?? ""
            let decoded = String(decoding: Data(base64Encoded: token) ?? Data(), as: UTF8.self)
            if decoded.hasSuffix("\0" + password) { return "\(tag) OK [CAPABILITY IMAP4rev1 MOVE UIDPLUS] Logged in\r\n" }
            return "\(tag) NO [AUTHENTICATIONFAILED] Invalid credentials\r\n"
        }
        if upper.hasPrefix("CAPABILITY") { return "* CAPABILITY IMAP4rev1 MOVE UIDPLUS\r\n\(tag) OK done\r\n" }
        if upper.hasPrefix("LIST") {
            return """
            * LIST (\\HasNoChildren) "/" "INBOX"\r
            * LIST (\\HasChildren \\Noselect) "/" "[Gmail]"\r
            * LIST (\\All \\HasNoChildren) "/" "[Gmail]/All Mail"\r
            * LIST (\\HasNoChildren \\Junk) "/" "[Gmail]/Spam"\r
            * LIST (\\HasNoChildren \\Trash) "/" "[Gmail]/Trash"\r
            * LIST (\\HasNoChildren \\Sent) "/" "[Gmail]/Sent Mail"\r
            \(tag) OK LIST done\r

            """
        }
        if upper.hasPrefix("SELECT") || upper.hasPrefix("EXAMINE") {
            let name = cmd.split(separator: "\"").dropFirst().first.map(String.init) ?? "INBOX"
            selected = name
            let count = boxes[name]?.count ?? 0
            return "* \(count) EXISTS\r\n* OK [UIDVALIDITY 42] ok\r\n* OK [UIDNEXT 100] ok\r\n\(tag) OK [READ-WRITE] selected\r\n"
        }
        if upper.hasPrefix("UID SEARCH") {
            let uids = (boxes[selected] ?? []).map { String($0.uid) }.joined(separator: " ")
            return "* SEARCH \(uids)\r\n\(tag) OK search done\r\n"
        }
        if upper.hasPrefix("UID FETCH") {
            let setText = cmd.split(separator: " ")[2]
            let wanted = Self.expand(String(setText))
            var out = ""
            for (i, m) in (boxes[selected] ?? []).enumerated() where wanted.contains(m.uid) {
                let flags = m.flags.joined(separator: " ")
                if upper.contains("BODY.PEEK[]") {
                    let raw = m.raw.replacingOccurrences(of: "\n", with: "\r\n")
                    out += "* \(i + 1) FETCH (UID \(m.uid) BODY[] {\(raw.utf8.count)}\r\n\(raw))\r\n"
                } else if upper.contains("BODY.PEEK[HEADER]") {
                    let (h, b) = MIMEParser.split(m.raw)
                    let header = h.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n\r\n"
                    let text = String(b.replacingOccurrences(of: "\n", with: "\r\n").prefix(2048))
                    out += "* \(i + 1) FETCH (UID \(m.uid) FLAGS (\(flags)) INTERNALDATE \"17-Jul-2026 02:44:25 -0700\" RFC822.SIZE \(m.raw.utf8.count) BODY[HEADER] {\(header.utf8.count)}\r\n\(header) BODY[TEXT]<0> {\(text.utf8.count)}\r\n\(text))\r\n"
                } else {
                    out += "* \(i + 1) FETCH (UID \(m.uid) FLAGS (\(flags)))\r\n"
                }
            }
            return out + "\(tag) OK fetch done\r\n"
        }
        if upper.hasPrefix("UID MOVE") {
            let p = cmd.split(separator: " ")
            let uids = Self.expand(String(p[2]))
            let dest = cmd.split(separator: "\"").dropFirst().first.map(String.init) ?? ""
            let moving = (boxes[selected] ?? []).filter { uids.contains($0.uid) }
            boxes[selected]?.removeAll { uids.contains($0.uid) }
            let start = UInt32(500 + (boxes[dest]?.count ?? 0))
            var renumbered = moving
            for i in renumbered.indices { renumbered[i].uid = start + UInt32(i) }
            boxes[dest, default: []] += renumbered
            let newSet = renumbered.map { String($0.uid) }.joined(separator: ",")
            let oldSet = moving.map { String($0.uid) }.joined(separator: ",")
            return "* OK [COPYUID 42 \(oldSet) \(newSet)] moved\r\n\(tag) OK move done\r\n"
        }
        if upper.hasPrefix("UID COPY") {
            let p = cmd.split(separator: " ")
            let uids = Self.expand(String(p[2]))
            let dest = cmd.split(separator: "\"").dropFirst().first.map(String.init) ?? ""
            var copies = (boxes[selected] ?? []).filter { uids.contains($0.uid) }
            let start = UInt32(700 + (boxes[dest]?.count ?? 0))
            for i in copies.indices { copies[i].uid = start + UInt32(i) }
            boxes[dest, default: []] += copies
            let oldSet = uids.sorted().map(String.init).joined(separator: ",")
            let newSet = copies.map { String($0.uid) }.joined(separator: ",")
            return "\(tag) OK [COPYUID 42 \(oldSet) \(newSet)] copied\r\n"
        }
        if upper.hasPrefix("UID STORE") {
            let p = cmd.split(separator: " ")
            let uids = Self.expand(String(p[2]))
            let add = p[3].hasPrefix("+")
            let flag = cmd.components(separatedBy: "(").last?.replacingOccurrences(of: ")", with: "") ?? ""
            for i in (boxes[selected] ?? []).indices where uids.contains(boxes[selected]![i].uid) {
                if add { boxes[selected]![i].flags.append(flag) } else { boxes[selected]![i].flags.removeAll { $0 == flag } }
            }
            return "\(tag) OK store done\r\n"
        }
        if upper.hasPrefix("LOGOUT") { return "* BYE bye\r\n\(tag) OK logout\r\n" }
        return "\(tag) BAD unknown\r\n"
    }

    static func expand(_ set: String) -> Set<UInt32> {
        var out = Set<UInt32>()
        for part in set.split(separator: ",") {
            let ends = part.split(separator: ":").compactMap { UInt32($0) }
            if ends.count == 2 { for u in ends[0]...ends[1] { out.insert(u) } }
            else if let u = ends.first { out.insert(u) }
        }
        return out
    }
}

enum Samples {
    static func message(from: String, subject: String, body: String, extraHeaders: String = "") -> String {
        """
        From: \(from)
        To: me@gmail.com
        Subject: \(subject)
        Date: Fri, 17 Jul 2026 09:44:25 +0000
        Message-ID: <\(UUID().uuidString)@example.com>
        Content-Type: text/plain; charset=utf-8
        \(extraHeaders.isEmpty ? "" : extraHeaders + "\n")
        \(body)
        """.replacingOccurrences(of: "\n\n\n", with: "\n\n")
    }
}
