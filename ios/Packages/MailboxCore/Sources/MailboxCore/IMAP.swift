import Foundation

// MARK: - Tokens

public indirect enum IMAPValue: Equatable, Sendable {
    case atom(String)
    case string(Data)
    case list([IMAPValue])
    case nilValue

    public var text: String? {
        switch self {
        case .atom(let s): return s
        case .string(let d): return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)
        case .nilValue: return nil
        case .list: return nil
        }
    }

    public var data: Data? {
        switch self {
        case .string(let d): return d
        case .atom(let s): return s.data(using: .utf8)
        default: return nil
        }
    }

    public var list: [IMAPValue]? {
        if case .list(let l) = self { return l }
        return nil
    }
}

/// Tokenizes one complete IMAP response (literals already inlined as `{n}\r\n<bytes>`).
public struct IMAPTokenizer {
    private let bytes: [UInt8]
    private var i = 0

    public init(_ data: Data) {
        bytes = Array(data)
    }

    public static func tokenize(_ data: Data) -> [IMAPValue] {
        var t = IMAPTokenizer(data)
        return t.parseSequence(until: nil)
    }

    private mutating func parseSequence(until close: UInt8?) -> [IMAPValue] {
        var out: [IMAPValue] = []
        while i < bytes.count {
            let c = bytes[i]
            if c == 0x20 || c == 0x0D || c == 0x0A || c == 0x09 { i += 1; continue }
            if let close, c == close { i += 1; return out }
            if c == UInt8(ascii: "(") {
                i += 1
                out.append(.list(parseSequence(until: UInt8(ascii: ")"))))
            } else if c == UInt8(ascii: ")") {
                i += 1 // stray
            } else if c == UInt8(ascii: "\"") {
                out.append(.string(parseQuoted()))
            } else if c == UInt8(ascii: "{"), let lit = parseLiteral() {
                out.append(.string(lit))
            } else {
                let atom = parseAtom()
                if atom.uppercased() == "NIL" { out.append(.nilValue) } else { out.append(.atom(atom)) }
            }
        }
        return out
    }

    private mutating func parseQuoted() -> Data {
        i += 1
        var out = Data()
        while i < bytes.count {
            let c = bytes[i]
            if c == UInt8(ascii: "\\"), i + 1 < bytes.count {
                out.append(bytes[i + 1]); i += 2; continue
            }
            if c == UInt8(ascii: "\"") { i += 1; break }
            out.append(c); i += 1
        }
        return out
    }

    private mutating func parseLiteral() -> Data? {
        let start = i
        var j = i + 1
        var n = 0
        var digits = 0
        while j < bytes.count, bytes[j] >= 0x30, bytes[j] <= 0x39 {
            n = n * 10 + Int(bytes[j] - 0x30); j += 1; digits += 1
        }
        if j < bytes.count, bytes[j] == UInt8(ascii: "+") { j += 1 } // LITERAL+
        guard digits > 0, j < bytes.count, bytes[j] == UInt8(ascii: "}") else { i = start; return nil }
        j += 1
        if j < bytes.count, bytes[j] == 0x0D { j += 1 }
        if j < bytes.count, bytes[j] == 0x0A { j += 1 }
        let end = min(bytes.count, j + n)
        i = end
        return Data(bytes[j..<end])
    }

    private mutating func parseAtom() -> String {
        var out = [UInt8]()
        while i < bytes.count {
            let c = bytes[i]
            if c == 0x20 || c == UInt8(ascii: "(") || c == UInt8(ascii: ")") || c == 0x0D || c == 0x0A { break }
            if c == UInt8(ascii: "[") {
                // Section spec: keep everything up to the matching ']' (may contain spaces/parens).
                var depth = 0
                while i < bytes.count {
                    let d = bytes[i]
                    out.append(d); i += 1
                    if d == UInt8(ascii: "[") { depth += 1 }
                    if d == UInt8(ascii: "]") { depth -= 1; if depth == 0 { break } }
                }
                continue
            }
            out.append(c); i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }
}

// MARK: - Modified UTF-7 (mailbox names)

public enum ModifiedUTF7 {
    public static func encode(_ s: String) -> String {
        var out = ""
        var pending: [UInt16] = []
        func flush() {
            guard !pending.isEmpty else { return }
            var data = Data()
            for u in pending { data.append(UInt8(u >> 8)); data.append(UInt8(u & 0xFF)) }
            let b64 = data.base64EncodedString().replacingOccurrences(of: "/", with: ",").replacingOccurrences(of: "=", with: "")
            out += "&" + b64 + "-"
            pending = []
        }
        for scalar in s.unicodeScalars {
            if scalar.value >= 0x20 && scalar.value <= 0x7E {
                flush()
                out += scalar == "&" ? "&-" : String(scalar)
            } else {
                pending.append(contentsOf: Array(String(scalar).utf16))
            }
        }
        flush()
        return out
    }

    public static func decode(_ s: String) -> String {
        var out = ""
        var rest = Substring(s)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            guard let dash = after.firstIndex(of: "-") else { out += rest[amp...]; return out }
            let chunk = after[..<dash]
            if chunk.isEmpty {
                out += "&"
            } else {
                var b64 = chunk.replacingOccurrences(of: ",", with: "/")
                while b64.count % 4 != 0 { b64 += "=" }
                if let data = Data(base64Encoded: b64) {
                    var units: [UInt16] = []
                    var idx = data.startIndex
                    while idx + 1 < data.endIndex {
                        units.append(UInt16(data[idx]) << 8 | UInt16(data[idx + 1]))
                        idx += 2
                    }
                    out += String(decoding: units, as: UTF16.self)
                }
            }
            rest = after[after.index(after: dash)...]
        }
        out += rest
        return out
    }
}

// MARK: - Results

public struct IMAPMailbox: Equatable, Sendable {
    public var name: String
    public var delimiter: String?
    public var attributes: [String]

    public var displayName: String { ModifiedUTF7.decode(name) }

    public func has(_ attribute: String) -> Bool {
        attributes.contains { $0.caseInsensitiveCompare(attribute) == .orderedSame }
    }
}

public struct IMAPSelectInfo: Equatable, Sendable {
    public var exists: Int = 0
    public var uidValidity: UInt32 = 0
    public var uidNext: UInt32 = 0
}

public struct FetchedMessage: Equatable, Sendable {
    public var uid: UInt32
    public var flags: [String]
    public var internalDate: Date?
    public var size: Int
    public var header: Data?
    public var partialText: Data?
    public var full: Data?
    public var attachments: [AttachmentInfo] = []
    /// Downloaded body parts by section number ("2", "1.2").
    public var sections: [String: Data] = [:]

    public var isSeen: Bool { flags.contains { $0.caseInsensitiveCompare("\\Seen") == .orderedSame } }
    public var isFlagged: Bool { flags.contains { $0.caseInsensitiveCompare("\\Flagged") == .orderedSame } }
}

public struct IMAPResponse: Sendable {
    public var raw: Data
    public var tokens: [IMAPValue]

    public var text: String { String(decoding: raw, as: UTF8.self) }
}

public enum IMAPParse {
    /// Parses `* LIST (\HasNoChildren \Trash) "/" "[Gmail]/Trash"`.
    public static func mailbox(_ tokens: [IMAPValue]) -> IMAPMailbox? {
        // tokens: *, LIST, (attrs), delim, name
        guard tokens.count >= 5, tokens[1].text?.uppercased() == "LIST" || tokens[1].text?.uppercased() == "XLIST" else { return nil }
        let attrs = tokens[2].list?.compactMap(\.text) ?? []
        let delim = tokens[3].text
        guard let name = tokens[4].text else { return nil }
        return IMAPMailbox(name: name, delimiter: delim, attributes: attrs)
    }

    /// Parses `* 3 FETCH (UID 9 FLAGS (\Seen) ...)`.
    public static func fetch(_ tokens: [IMAPValue]) -> FetchedMessage? {
        guard tokens.count >= 4, tokens[2].text?.uppercased() == "FETCH", let items = tokens[3].list else { return nil }
        var msg = FetchedMessage(uid: 0, flags: [], internalDate: nil, size: 0)
        var idx = 0
        while idx + 1 < items.count {
            let key = (items[idx].text ?? "").uppercased()
            let value = items[idx + 1]
            switch key {
            case "UID": msg.uid = UInt32(value.text ?? "") ?? 0
            case "FLAGS": msg.flags = value.list?.compactMap(\.text) ?? []
            case "INTERNALDATE": msg.internalDate = MailDate.parse(value.text)
            case "RFC822.SIZE": msg.size = Int(value.text ?? "") ?? 0
            case "BODY[HEADER]", "RFC822.HEADER": msg.header = value.data
            case "BODY[]", "RFC822": msg.full = value.data
            case "BODYSTRUCTURE": msg.attachments = BodyStructure.attachments(value)
            default:
                if key.hasPrefix("BODY[TEXT]") { msg.partialText = value.data }
                else if key.hasPrefix("BODY["), let close = key.firstIndex(of: "]"),
                        key[key.index(key.startIndex, offsetBy: 5)..<close].first?.isNumber == true {
                    msg.sections[String(key[key.index(key.startIndex, offsetBy: 5)..<close])] = value.data
                }
                else if key.hasPrefix("BODY[HEADER") { msg.header = value.data }
                else if key.hasPrefix("BODY[]") { msg.full = value.data }
            }
            idx += 2
        }
        return msg.uid == 0 ? nil : msg
    }

    public static func search(_ tokens: [IMAPValue]) -> [UInt32] {
        guard tokens.count >= 2, tokens[1].text?.uppercased() == "SEARCH" else { return [] }
        return tokens.dropFirst(2).compactMap { $0.text.flatMap { UInt32($0) } }
    }

    /// Parses `[APPENDUID 42 1201]` into the new message's UID.
    public static func appendUID(_ text: String) -> UInt32? {
        guard let r = text.range(of: "[APPENDUID ", options: .caseInsensitive) else { return nil }
        let parts = text[r.upperBound...].prefix(while: { $0 != "]" }).split(separator: " ")
        return parts.count == 2 ? UInt32(parts[1]) : nil
    }

    /// Parses `[COPYUID 42 1:3 101:103]` into old→new UIDs.
    public static func copyUID(_ text: String) -> [UInt32: UInt32]? {
        guard let r = text.range(of: "[COPYUID ", options: .caseInsensitive) else { return nil }
        let inside = text[r.upperBound...].prefix(while: { $0 != "]" })
        let parts = inside.split(separator: " ")
        guard parts.count == 3 else { return nil }
        func expand(_ s: Substring) -> [UInt32] {
            s.split(separator: ",").flatMap { piece -> [UInt32] in
                let ends = piece.split(separator: ":").compactMap { UInt32($0) }
                if ends.count == 2 { return Array(min(ends[0], ends[1])...max(ends[0], ends[1])) }
                return ends
            }
        }
        let old = expand(parts[1]), new = expand(parts[2])
        guard old.count == new.count, !old.isEmpty else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(old, new))
    }

    public static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Compresses UIDs into an IMAP sequence set, e.g. 1:3,7,9:10.
    public static func sequenceSet(_ uids: [UInt32]) -> String {
        let sorted = Array(Set(uids)).sorted()
        guard var start = sorted.first else { return "" }
        var prev = start
        var parts: [String] = []
        for uid in sorted.dropFirst() {
            if uid == prev + 1 { prev = uid; continue }
            parts.append(start == prev ? "\(start)" : "\(start):\(prev)")
            start = uid; prev = uid
        }
        parts.append(start == prev ? "\(start)" : "\(start):\(prev)")
        return parts.joined(separator: ",")
    }

    public static func searchDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "d-MMM-yyyy"
        return f.string(from: date)
    }
}

// MARK: - Client

public actor IMAPClient {
    private let transport: MailTransport
    private let reader: LineReader
    private var tagCounter = 0
    public private(set) var capabilities: Set<String> = []
    public private(set) var selected: String?
    /// Text of the last tagged OK (e.g. holds COPYUID for UID COPY).
    public private(set) var lastStatus = ""

    public init(transport: MailTransport) {
        self.transport = transport
        self.reader = LineReader(transport: transport)
    }

    /// Reads one full response unit, inlining any literals.
    private func readResponse() async throws -> Data {
        var unit = Data()
        while true {
            let line = try await reader.readLine()
            unit.append(line)
            if let n = Self.trailingLiteralLength(line) {
                unit.append(try await reader.readExactly(n))
                continue
            }
            return unit
        }
    }

    static func trailingLiteralLength(_ line: Data) -> Int? {
        var bytes = Array(line)
        while let last = bytes.last, last == 0x0A || last == 0x0D { bytes.removeLast() }
        guard bytes.last == UInt8(ascii: "}") else { return nil }
        bytes.removeLast()
        if bytes.last == UInt8(ascii: "+") { bytes.removeLast() }
        var digits: [UInt8] = []
        while let last = bytes.last, last >= 0x30, last <= 0x39 { digits.insert(last, at: 0); bytes.removeLast() }
        guard bytes.last == UInt8(ascii: "{"), !digits.isEmpty else { return nil }
        return Int(String(decoding: digits, as: UTF8.self))
    }

    public func connect() async throws {
        try await transport.open()
        let greeting = try await readResponse()
        let text = String(decoding: greeting, as: UTF8.self)
        guard text.hasPrefix("* OK") || text.hasPrefix("* PREAUTH") else {
            throw MailError.protocolError(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        parseCapabilities(text)
    }

    private func parseCapabilities(_ text: String) {
        guard let r = text.range(of: "CAPABILITY", options: .caseInsensitive) else { return }
        var rest = text[r.upperBound...]
        if let close = rest.firstIndex(of: "]") { rest = rest[..<close] }
        capabilities = Set(rest.split(whereSeparator: { $0.isWhitespace }).map { $0.uppercased() })
    }

    /// Runs a command; `literals` are sent after server continuation requests.
    @discardableResult
    /// `keepPartial`: a NO answer still returns what arrived before it. Gmail answers a FETCH with
    /// "NO Some messages could not be FETCHed" when one email is unreadable, yet sends all the others.
    public func run(_ command: String, literals: [Data] = [], keepPartial: Bool = false) async throws -> [IMAPResponse] {
        tagCounter += 1
        let tag = String(format: "M%03d", tagCounter)
        var pieces = literals
        try await transport.send(Data("\(tag) \(command)\r\n".utf8))
        var responses: [IMAPResponse] = []
        while true {
            let unit = try await readResponse()
            if unit.first == UInt8(ascii: "+") {
                if !pieces.isEmpty {
                    var lit = pieces.removeFirst()
                    if pieces.isEmpty { lit.append(contentsOf: Array("\r\n".utf8)) }
                    try await transport.send(lit)
                }
                continue
            }
            let text = String(decoding: unit, as: UTF8.self)
            if text.hasPrefix(tag + " ") {
                let status = text.dropFirst(tag.count + 1)
                if status.uppercased().hasPrefix("OK") {
                    lastStatus = String(status)
                    if status.contains("CAPABILITY") { parseCapabilities(String(status)) }
                    return responses
                }
                let message = status.trimmingCharacters(in: .whitespacesAndNewlines)
                if keepPartial && status.uppercased().hasPrefix("NO") {
                    lastStatus = String(status)
                    return responses
                }
                if command.uppercased().hasPrefix("LOGIN") || command.uppercased().hasPrefix("AUTHENTICATE") {
                    throw MailError.authenticationFailed(message)
                }
                throw MailError.commandFailed(message)
            }
            if text.hasPrefix("* CAPABILITY") { parseCapabilities(text) }
            if text.hasPrefix("* BYE") && !command.uppercased().hasPrefix("LOGOUT") {
                throw MailError.connectionClosed
            }
            responses.append(IMAPResponse(raw: unit, tokens: IMAPTokenizer.tokenize(unit)))
        }
    }

    /// IMAP IDLE on the selected folder: the server tells us the moment new mail arrives, instead of us asking
    /// every minute. Returns true as soon as the server reports new mail, false when `maxWait` passes with
    /// nothing new. Either way the IDLE is ended (DONE) and the connection can be used again.
    ///
    /// `exists`: how many emails SELECT/EXAMINE said the folder holds. Only a count above that is new mail:
    /// some servers repeat the current count when IDLE starts, which would otherwise read as new mail every
    /// time and set off a check, a fresh IDLE and another check without end.
    /// `doneGrace`: how long to wait for the server to answer DONE. A server answers at once; silence means the
    /// connection died unnoticed (the network dropped), so it is closed rather than waited on until the read
    /// times out many minutes later.
    public func idle(maxWait: TimeInterval, exists: Int? = nil, doneGrace: TimeInterval = 30) async throws -> Bool {
        tagCounter += 1
        let tag = String(format: "M%03d", tagCounter)
        try await transport.send(Data("\(tag) IDLE\r\n".utf8))
        let done = IdleDone(transport: transport, grace: doneGrace)
        let timer = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(0, maxWait) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await done.send()
        }
        defer { timer.cancel() }
        var count = exists
        var newMail = false
        do {
            while true {
                let unit = try await readResponse()
                if unit.first == UInt8(ascii: "+") { continue }
                let text = String(decoding: unit, as: UTF8.self)
                if text.hasPrefix(tag + " ") {
                    let status = text.dropFirst(tag.count + 1)
                    guard status.uppercased().hasPrefix("OK") else {
                        throw MailError.commandFailed(status.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    await done.finish()
                    return newMail
                }
                if text.hasPrefix("* BYE") { throw MailError.connectionClosed }
                if Self.reportsNewMail(text, known: &count) && !newMail {
                    newMail = true
                    timer.cancel()
                    await done.send()
                }
            }
        } catch {
            await done.finish()
            throw error
        }
    }

    /// "* 12 EXISTS" with a count above the folder's known count means new mail. "* 3 EXPUNGE" lowers the
    /// known count, so an email arriving after one was deleted still counts. With no known count, any
    /// EXISTS counts.
    static func reportsNewMail(_ line: String, known: inout Int?) -> Bool {
        let parts = line.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ")
        guard parts.count >= 3, parts[0] == "*", let n = Int(parts[1]) else { return false }
        switch parts[2].uppercased() {
        case "EXISTS":
            defer { known = n }
            guard let before = known else { return true }
            return n > before
        case "EXPUNGE":
            if let before = known { known = max(0, before - 1) }
            return false
        default:
            return false
        }
    }

    static func reportsNewMail(_ line: String) -> Bool {
        var known: Int? = nil
        return reportsNewMail(line, known: &known)
    }

    /// Drops the connection without the polite LOGOUT, for a connection that may be dead (LOGOUT would wait
    /// for an answer that never comes).
    public func disconnect() {
        transport.close()
    }

    public func login(username: String, password: String) async throws {
        if capabilities.isEmpty { try await run("CAPABILITY") }
        if let google = OAuthCredential.parse(password) {
            // Signed in with Google: a short-lived access token over XOAUTH2. If Google refuses, it sends
            // a "+" with the reason; the empty piece answers it so the server can finish with NO.
            let access = try await GoogleTokens.shared.accessToken(clientID: google.clientID, refreshToken: google.refreshToken)
            let token = OAuthCredential.xoauth2(user: username, accessToken: access)
            try await run("AUTHENTICATE XOAUTH2 \(token)", literals: [Data()])
        } else if capabilities.contains("AUTH=PLAIN") {
            let token = Data("\0\(username)\0\(password)".utf8).base64EncodedString()
            if capabilities.contains("SASL-IR") {
                try await run("AUTHENTICATE PLAIN \(token)")
            } else {
                try await run("AUTHENTICATE PLAIN", literals: [Data(token.utf8)])
            }
        } else {
            try await run("LOGIN \(IMAPParse.quote(username)) \(IMAPParse.quote(password))")
        }
        // Capabilities often change after login.
        if !capabilities.contains("MOVE") && !capabilities.contains("UIDPLUS") {
            try? await run("CAPABILITY")
        }
    }

    public func listMailboxes() async throws -> [IMAPMailbox] {
        let responses = try await run("LIST \"\" \"*\"")
        return responses.compactMap { IMAPParse.mailbox($0.tokens) }
    }

    @discardableResult
    public func select(_ mailbox: String, readOnly: Bool = false) async throws -> IMAPSelectInfo {
        let verb = readOnly ? "EXAMINE" : "SELECT"
        let responses = try await run("\(verb) \(IMAPParse.quote(ModifiedUTF7.encode(mailbox)))")
        selected = mailbox
        var info = IMAPSelectInfo()
        for r in responses {
            let t = r.text
            let tokens = r.tokens
            if tokens.count >= 3, tokens[2].text?.uppercased() == "EXISTS" { info.exists = Int(tokens[1].text ?? "") ?? 0 }
            if let v = Self.bracketNumber(t, key: "UIDVALIDITY") { info.uidValidity = v }
            if let v = Self.bracketNumber(t, key: "UIDNEXT") { info.uidNext = v }
        }
        return info
    }

    static func bracketNumber(_ text: String, key: String) -> UInt32? {
        guard let r = text.range(of: "[\(key) ") else { return nil }
        let digits = text[r.upperBound...].prefix(while: { $0.isNumber })
        return UInt32(digits)
    }

    public func uidSearch(_ criteria: String) async throws -> [UInt32] {
        let responses = try await run("UID SEARCH \(criteria)")
        return responses.flatMap { IMAPParse.search($0.tokens) }
    }

    /// Headers + first 2 KB of text for list rows.
    public func fetchSummaries(uids: [UInt32]) async throws -> [FetchedMessage] {
        guard !uids.isEmpty else { return [] }
        let set = IMAPParse.sequenceSet(uids)
        let responses = try await run("UID FETCH \(set) (UID FLAGS INTERNALDATE RFC822.SIZE BODY.PEEK[HEADER] BODY.PEEK[TEXT]<0.12288> BODYSTRUCTURE)",
                                      keepPartial: true)
        return responses.compactMap { IMAPParse.fetch($0.tokens) }
    }

    /// Just the headers: a lighter fetch for an email the full one couldn't read, so it still shows up.
    public func fetchHeaders(uids: [UInt32]) async throws -> [FetchedMessage] {
        guard !uids.isEmpty else { return [] }
        let responses = try await run("UID FETCH \(IMAPParse.sequenceSet(uids)) (UID FLAGS INTERNALDATE RFC822.SIZE BODY.PEEK[HEADER])",
                                      keepPartial: true)
        return responses.compactMap { IMAPParse.fetch($0.tokens) }
    }

    /// Downloads one body part (an attachment) by its section number.
    public func fetchPart(uid: UInt32, section: String) async throws -> Data? {
        let responses = try await run("UID FETCH \(uid) (UID BODY.PEEK[\(section)])")
        return responses.compactMap { IMAPParse.fetch($0.tokens) }.first(where: { $0.uid == uid })?.sections[section]
    }

    /// Server-side search (Gmail understands its own search syntax via X-GM-RAW).
    public func search(_ criteria: String) async throws -> [UInt32] {
        try await uidSearch(criteria)
    }

    public func fetchFlags(uids: [UInt32]) async throws -> [FetchedMessage] {
        guard !uids.isEmpty else { return [] }
        let responses = try await run("UID FETCH \(IMAPParse.sequenceSet(uids)) (UID FLAGS)")
        return responses.compactMap { IMAPParse.fetch($0.tokens) }
    }

    public func fetchFull(uid: UInt32) async throws -> Data? {
        let responses = try await run("UID FETCH \(uid) (UID BODY.PEEK[])")
        return responses.compactMap { IMAPParse.fetch($0.tokens) }.first(where: { $0.uid == uid })?.full
    }

    public func setFlags(_ flags: [String], uids: [UInt32], add: Bool) async throws {
        guard !uids.isEmpty else { return }
        let op = add ? "+FLAGS.SILENT" : "-FLAGS.SILENT"
        try await run("UID STORE \(IMAPParse.sequenceSet(uids)) \(op) (\(flags.joined(separator: " ")))")
    }

    /// Moves messages; returns old→new UID pairs when the server reports them (UIDPLUS).
    @discardableResult
    public func move(uids: [UInt32], to mailbox: String) async throws -> [UInt32: UInt32] {
        guard !uids.isEmpty else { return [:] }
        let set = IMAPParse.sequenceSet(uids)
        let dest = IMAPParse.quote(ModifiedUTF7.encode(mailbox))
        var texts: [String] = []
        if capabilities.contains("MOVE") {
            texts = try await run("UID MOVE \(set) \(dest)").map(\.text)
            texts.append(lastStatus)
        } else {
            try await run("UID COPY \(set) \(dest)")
            texts = [lastStatus]
            try await run("UID STORE \(set) +FLAGS.SILENT (\\Deleted)")
            if capabilities.contains("UIDPLUS") { try await run("UID EXPUNGE \(set)") } else { try await run("EXPUNGE") }
        }
        for t in texts { if let map = IMAPParse.copyUID(t) { return map } }
        return [:]
    }

    /// Copies messages (on Gmail this adds a label without removing others).
    @discardableResult
    public func copy(uids: [UInt32], to mailbox: String) async throws -> [UInt32: UInt32] {
        guard !uids.isEmpty else { return [:] }
        try await run("UID COPY \(IMAPParse.sequenceSet(uids)) \(IMAPParse.quote(ModifiedUTF7.encode(mailbox)))")
        return IMAPParse.copyUID(lastStatus) ?? [:]
    }

    /// Appends a message; returns its new UID when the server reports it (UIDPLUS).
    @discardableResult
    public func append(_ message: Data, to mailbox: String, flags: [String] = ["\\Seen"]) async throws -> UInt32? {
        let dest = IMAPParse.quote(ModifiedUTF7.encode(mailbox))
        try await run("APPEND \(dest) (\(flags.joined(separator: " "))) {\(message.count)}", literals: [message])
        return IMAPParse.appendUID(lastStatus)
    }

    /// Permanently removes messages from the selected mailbox.
    public func remove(uids: [UInt32]) async throws {
        guard !uids.isEmpty else { return }
        let set = IMAPParse.sequenceSet(uids)
        try await run("UID STORE \(set) +FLAGS.SILENT (\\Deleted)")
        if capabilities.contains("UIDPLUS") { try await run("UID EXPUNGE \(set)") } else { try await run("EXPUNGE") }
    }

    public func createMailbox(_ name: String) async throws {
        try await run("CREATE \(IMAPParse.quote(ModifiedUTF7.encode(name)))")
    }

    public func logout() async {
        _ = try? await run("LOGOUT")
        transport.close()
    }
}

/// Ends an IDLE exactly once, whether new mail or the time limit gets there first: a second DONE would
/// confuse the server. If the server doesn't answer DONE within `grace`, the connection is dead: it's closed,
/// which ends the wait for the answer at once.
actor IdleDone {
    private let transport: MailTransport
    private let grace: TimeInterval
    private var sent = false
    private var finished = false
    init(transport: MailTransport, grace: TimeInterval = 30) {
        self.transport = transport
        self.grace = grace
    }
    func send() async {
        guard !sent, !finished else { return }
        sent = true
        try? await transport.send(Data("DONE\r\n".utf8))
        let wait = UInt64(max(0, grace) * 1_000_000_000)
        Task {
            try? await Task.sleep(nanoseconds: wait)
            await self.closeIfUnanswered()
        }
    }
    /// The IDLE is over (answered or failed): nothing more to watch.
    func finish() { finished = true }
    private func closeIfUnanswered() {
        guard !finished else { return }
        finished = true
        transport.close()
    }
}
