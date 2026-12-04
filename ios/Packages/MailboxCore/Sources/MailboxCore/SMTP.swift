import Foundation

public struct OutgoingMessage: Sendable, Equatable {
    public var from: EmailAddress
    public var to: [EmailAddress]
    public var cc: [EmailAddress]
    public var bcc: [EmailAddress]
    public var subject: String
    public var body: String
    public var inReplyTo: String?
    public var references: [String]
    /// The formatted version (bold, links, lists…). Sent alongside the plain text when set.
    public var html: String?
    public var attachments: [OutgoingAttachment]

    public init(from: EmailAddress, to: [EmailAddress], cc: [EmailAddress] = [], bcc: [EmailAddress] = [],
                subject: String, body: String, inReplyTo: String? = nil, references: [String] = [],
                html: String? = nil, attachments: [OutgoingAttachment] = []) {
        self.html = html
        self.attachments = attachments
        self.from = from
        self.to = to
        self.cc = cc
        self.bcc = bcc
        self.subject = subject
        self.body = body
        self.inReplyTo = inReplyTo
        self.references = references
    }

    public var allRecipients: [EmailAddress] { to + cc + bcc }
}

/// A file sent with an email.
public struct OutgoingAttachment: Sendable, Equatable {
    public var filename: String
    public var mimeType: String
    public var data: Data

    public init(filename: String, mimeType: String, data: Data) {
        self.filename = filename
        self.mimeType = mimeType.isEmpty ? "application/octet-stream" : mimeType
        self.data = data
    }
}

public enum MessageComposer {
    /// Builds an RFC 5322 message (UTF-8, quoted-printable body). Bcc is never written.
    public static func build(_ m: OutgoingMessage, date: Date = Date(), messageID: String? = nil) -> (data: Data, messageID: String) {
        let domain = m.from.domain.isEmpty ? "mailbox.local" : m.from.domain
        let id = messageID ?? "<\(UUID().uuidString.lowercased())@\(domain)>"
        var lines: [String] = []
        lines.append("Date: \(MailDate.format(date))")
        lines.append("From: \(AddressParser.format(m.from))")
        if !m.to.isEmpty { lines.append("To: \(m.to.map(AddressParser.format).joined(separator: ", "))") }
        if !m.cc.isEmpty { lines.append("Cc: \(m.cc.map(AddressParser.format).joined(separator: ", "))") }
        lines.append("Subject: \(EncodedWord.encodeIfNeeded(m.subject))")
        lines.append("Message-ID: \(id)")
        if let reply = m.inReplyTo, !reply.isEmpty { lines.append("In-Reply-To: \(reply)") }
        if !m.references.isEmpty { lines.append("References: \(m.references.joined(separator: " "))") }
        lines.append("MIME-Version: 1.0")
        lines.append("X-Mailer: Mailbox")
        let html = m.html.flatMap { $0.isEmpty ? nil : $0 }
        if html == nil && m.attachments.isEmpty {
            lines.append("Content-Type: text/plain; charset=utf-8; format=flowed")
            lines.append("Content-Transfer-Encoding: quoted-printable")
            let text = lines.joined(separator: "\r\n") + "\r\n\r\n" + TransferEncoding.encodeQuotedPrintable(m.body) + "\r\n"
            return (Data(text.utf8), id)
        }
        let seed = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        // The words: plain text, plus the formatted version when there is one.
        var textPart: [String]
        let plain = ["Content-Type: text/plain; charset=utf-8; format=flowed", "Content-Transfer-Encoding: quoted-printable",
                     "", TransferEncoding.encodeQuotedPrintable(m.body)]
        if let html {
            let alt = "alt-" + seed
            textPart = ["Content-Type: multipart/alternative; boundary=\"\(alt)\"", "", "--" + alt] + plain
            textPart += ["--" + alt, "Content-Type: text/html; charset=utf-8", "Content-Transfer-Encoding: quoted-printable",
                         "", TransferEncoding.encodeQuotedPrintable(html), "--" + alt + "--"]
        } else {
            textPart = plain
        }
        var body: [String]
        if m.attachments.isEmpty {
            body = textPart
        } else {
            let mixed = "mix-" + seed
            body = ["Content-Type: multipart/mixed; boundary=\"\(mixed)\"", "", "--" + mixed] + textPart
            for a in m.attachments {
                let name = filenameParameter(a.filename)
                body += ["--" + mixed,
                         "Content-Type: \(a.mimeType); \(name.replacingOccurrences(of: "filename", with: "name"))",
                         "Content-Disposition: attachment; \(name)",
                         "Content-Transfer-Encoding: base64", "",
                         a.data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])]
            }
            body.append("--" + mixed + "--")
        }
        // The first lines of the body are the top part's own headers.
        let headerEnd = body.firstIndex(of: "") ?? 0
        lines += body[..<headerEnd]
        let rest = body[(headerEnd + 1)...]
        let text = lines.joined(separator: "\r\n") + "\r\n\r\n" + rest.joined(separator: "\r\n") + "\r\n"
        return (Data(text.utf8), id)
    }

    /// `filename="report.pdf"`, or the RFC 2231 form for names with accents or other non-ASCII letters.
    static func filenameParameter(_ raw: String) -> String {
        let name = raw.replacingOccurrences(of: "\"", with: "'").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        if name.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 32 }) { return "filename=\"\(name)\"" }
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        allowed.insert(charactersIn: "-._~")
        let encoded = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? "attachment"
        return "filename*=utf-8''\(encoded)"
    }

    /// "Re: " prefix without stacking.
    public static func replySubject(_ subject: String) -> String {
        let lower = subject.lowercased()
        if lower.hasPrefix("re:") || lower.hasPrefix("re :") { return subject }
        return "Re: " + subject
    }

    public static func forwardSubject(_ subject: String) -> String {
        let lower = subject.lowercased()
        if lower.hasPrefix("fwd:") || lower.hasPrefix("fw:") { return subject }
        return "Fwd: " + subject
    }

    public static func quoted(_ body: String, from: EmailAddress, date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        let header = "On \(f.string(from: date)), \(from.displayName) <\(from.address)> wrote:"
        let quotedLines = body.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }
        return "\n\n" + header + "\n" + quotedLines.joined(separator: "\n")
    }

    /// Escapes leading dots for the SMTP DATA phase and normalises line endings.
    public static func dotStuff(_ data: Data) -> Data {
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        let stuffed = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasPrefix(".") ? "." + $0 : String($0) }
            .joined(separator: "\r\n")
        return Data(stuffed.utf8)
    }
}

public actor SMTPClient {
    private let transport: MailTransport
    private let reader: LineReader
    private let security: SecurityMode
    private let heloName: String

    public init(transport: MailTransport, security: SecurityMode, heloName: String = "mailbox.local") {
        self.transport = transport
        self.reader = LineReader(transport: transport)
        self.security = security
        self.heloName = heloName
    }

    /// Reads a (possibly multi-line) reply; returns code and lines.
    private func readReply() async throws -> (code: Int, lines: [String]) {
        var lines: [String] = []
        while true {
            let raw = String(decoding: try await reader.readLine(), as: UTF8.self)
                .trimmingCharacters(in: .newlines)
            lines.append(raw)
            guard raw.count >= 3, let code = Int(raw.prefix(3)) else {
                throw MailError.protocolError(raw)
            }
            let sep = raw.count > 3 ? raw[raw.index(raw.startIndex, offsetBy: 3)] : " "
            if sep != "-" { return (code, lines) }
        }
    }

    @discardableResult
    private func command(_ line: String, expect: ClosedRange<Int>, isAuth: Bool = false) async throws -> [String] {
        try await transport.send(Data((line + "\r\n").utf8))
        let reply = try await readReply()
        guard expect.contains(reply.code) else {
            let text = reply.lines.joined(separator: " ")
            if isAuth { throw MailError.authenticationFailed(text) }
            throw MailError.commandFailed(text)
        }
        return reply.lines
    }

    @discardableResult
    public func send(_ message: OutgoingMessage, built: (data: Data, messageID: String)? = nil, username: String, password: String) async throws -> (data: Data, messageID: String) {
        do {
            return try await deliver(message, built: built, username: username, password: password)
        } catch {
            // A refusal or a dropped line before the email went over: don't leave the connection open.
            transport.close()
            throw error
        }
    }

    private func deliver(_ message: OutgoingMessage, built: (data: Data, messageID: String)?, username: String, password: String) async throws -> (data: Data, messageID: String) {
        try await transport.open()
        let greeting = try await readReply()
        guard greeting.code == 220 else { throw MailError.protocolError(greeting.lines.joined()) }
        var ehlo = try await command("EHLO \(heloName)", expect: 250...250)
        if security == .startTLS {
            guard ehlo.contains(where: { $0.uppercased().contains("STARTTLS") }) else { throw MailError.tlsUnavailable }
            try await command("STARTTLS", expect: 220...220)
            reader.reset()
            try await transport.startTLS()
            ehlo = try await command("EHLO \(heloName)", expect: 250...250)
        }
        let authLine = ehlo.first(where: { $0.uppercased().contains("AUTH") })?.uppercased() ?? ""
        if let google = OAuthCredential.parse(password) {
            let access = try await GoogleTokens.shared.accessToken(clientID: google.clientID, refreshToken: google.refreshToken)
            let token = OAuthCredential.xoauth2(user: username, accessToken: access)
            // On a refusal Google answers 334 with the reason; an empty line then brings the final error.
            let reply = try await command("AUTH XOAUTH2 \(token)", expect: 235...334, isAuth: true)
            if reply.first?.hasPrefix("334") == true {
                try await command("", expect: 235...235, isAuth: true)
            }
        } else if authLine.contains("PLAIN") || !authLine.contains("LOGIN") {
            let token = Data("\0\(username)\0\(password)".utf8).base64EncodedString()
            try await command("AUTH PLAIN \(token)", expect: 235...235, isAuth: true)
        } else {
            try await command("AUTH LOGIN", expect: 334...334, isAuth: true)
            try await command(Data(username.utf8).base64EncodedString(), expect: 334...334, isAuth: true)
            try await command(Data(password.utf8).base64EncodedString(), expect: 235...235, isAuth: true)
        }
        try await command("MAIL FROM:<\(message.from.address)>", expect: 250...250)
        for rcpt in message.allRecipients {
            try await command("RCPT TO:<\(rcpt.address)>", expect: 250...251)
        }
        try await command("DATA", expect: 354...354)
        let built = built ?? MessageComposer.build(message)
        var payload = MessageComposer.dotStuff(built.data)
        payload.append(Data("\r\n.\r\n".utf8))
        // Once the whole email has gone over, a dropped connection doesn't mean it wasn't sent.
        let done: (code: Int, lines: [String])
        do {
            try await transport.send(payload)
            done = try await readReply()
        } catch {
            transport.close()
            throw MailError.maybeSent
        }
        guard done.code == 250 else { throw MailError.commandFailed(done.lines.joined(separator: " ")) }
        _ = try? await command("QUIT", expect: 200...299)
        transport.close()
        return built
    }
}
