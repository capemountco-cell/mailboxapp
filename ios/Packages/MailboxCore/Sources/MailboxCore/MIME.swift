import Foundation
#if canImport(CoreFoundation) && canImport(Darwin)
import CoreFoundation
#endif

// MARK: - Charsets

public enum Charset {
    public static func encoding(named raw: String?) -> String.Encoding {
        let name = (raw ?? "utf-8").trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
        switch name {
        case "utf-8", "utf8", "": return .utf8
        case "us-ascii", "ascii": return .ascii
        case "iso-8859-1", "latin1", "iso8859-1", "l1": return .isoLatin1
        case "windows-1252", "cp1252", "x-cp1252": return .windowsCP1252
        case "iso-8859-2", "latin2": return .isoLatin2
        case "utf-16": return .utf16
        case "shift_jis", "shift-jis", "sjis": return .shiftJIS
        case "iso-2022-jp": return .iso2022JP
        case "euc-jp": return .japaneseEUC
        default:
            #if canImport(Darwin)
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if cf != kCFStringEncodingInvalidId {
                return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
            }
            #endif
            return .utf8
        }
    }

    /// Decode bytes, never failing: tries the declared charset, then UTF-8, then Latin-1.
    public static func decode(_ data: Data, charset: String?) -> String {
        let enc = encoding(named: charset)
        if let s = String(data: data, encoding: enc) { return s }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }
}

// MARK: - Transfer encodings

public enum TransferEncoding {
    public static func decodeQuotedPrintable(_ input: String, isHeader: Bool = false) -> Data {
        var out = Data()
        let bytes = Array(input.utf8)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "=") {
                // Soft line break.
                if i + 1 < bytes.count, bytes[i + 1] == UInt8(ascii: "\r") || bytes[i + 1] == UInt8(ascii: "\n") {
                    i += 1
                    if bytes[i] == UInt8(ascii: "\r"), i + 1 < bytes.count, bytes[i + 1] == UInt8(ascii: "\n") { i += 1 }
                    i += 1
                    continue
                }
                if i + 2 < bytes.count, let h = hex(bytes[i + 1]), let l = hex(bytes[i + 2]) {
                    out.append(h << 4 | l)
                    i += 3
                    continue
                }
                out.append(b)
                i += 1
            } else if isHeader && b == UInt8(ascii: "_") {
                out.append(UInt8(ascii: " "))
                i += 1
            } else {
                out.append(b)
                i += 1
            }
        }
        return out
    }

    public static func encodeQuotedPrintable(_ text: String) -> String {
        var lines: [String] = []
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            var current = ""
            let bytes = Array(String(line).utf8)
            for (index, b) in bytes.enumerated() {
                var piece: String
                let isLast = index == bytes.count - 1
                if (b >= 33 && b <= 126 && b != UInt8(ascii: "=")) || (b == 32 && !isLast) {
                    piece = String(UnicodeScalar(b))
                } else {
                    piece = String(format: "=%02X", b)
                }
                if current.utf8.count + piece.utf8.count > 75 {
                    lines.append(current + "=")
                    current = ""
                }
                current += piece
            }
            lines.append(current)
        }
        return lines.joined(separator: "\r\n")
    }

    public static func decodeBase64(_ input: String) -> Data {
        let cleaned = input.filter { !$0.isWhitespace }
        var padded = cleaned.replacingOccurrences(of: "=", with: "")
        if padded.count % 4 == 1 { padded.removeLast() }
        while padded.count % 4 != 0 { padded += "=" }
        return Data(base64Encoded: padded) ?? Data()
    }

    private static func hex(_ c: UInt8) -> UInt8? {
        switch c {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return c - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return c - UInt8(ascii: "A") + 10
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return c - UInt8(ascii: "a") + 10
        default: return nil
        }
    }
}

// MARK: - Headers

public struct MailHeaders: Sendable, Hashable {
    /// Lower-cased name → values in order.
    public private(set) var fields: [(name: String, value: String)]

    public static func == (lhs: MailHeaders, rhs: MailHeaders) -> Bool {
        lhs.fields.map { $0.name + ":" + $0.value } == rhs.fields.map { $0.name + ":" + $0.value }
    }

    public func hash(into hasher: inout Hasher) {
        for f in fields { hasher.combine(f.name); hasher.combine(f.value) }
    }

    public init(fields: [(name: String, value: String)] = []) {
        self.fields = fields
    }

    /// Parses an RFC 5322 header block, unfolding continuation lines.
    public init(parsing block: String) {
        var result: [(String, String)] = []
        let lines = block.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        for raw in lines {
            let line = String(raw)
            if line.isEmpty { break }
            if let first = line.first, first == " " || first == "\t" {
                if !result.isEmpty {
                    result[result.count - 1].1 += " " + line.trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            result.append((name, value))
        }
        self.fields = result
    }

    public subscript(name: String) -> String? {
        let key = name.lowercased()
        return fields.first(where: { $0.name == key })?.value
    }

    public func all(_ name: String) -> [String] {
        let key = name.lowercased()
        return fields.filter { $0.name == key }.map(\.value)
    }

    /// Decoded (RFC 2047) value.
    public func decoded(_ name: String) -> String? {
        self[name].map(EncodedWord.decode)
    }
}

/// Splits "type/subtype; key=value; key2="value 2"" into parts.
public struct HeaderValue: Sendable {
    public var value: String
    public var params: [String: String]

    public init(_ raw: String) {
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        for ch in raw {
            if ch == "\"" { inQuotes.toggle(); current.append(ch); continue }
            if ch == ";" && !inQuotes { parts.append(current); current = ""; continue }
            current.append(ch)
        }
        parts.append(current)
        value = parts.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        var p: [String: String] = [:]
        for part in parts.dropFirst() {
            guard let eq = part.firstIndex(of: "=") else { continue }
            var key = part[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            var val = part[part.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if val.hasPrefix("\"") && val.hasSuffix("\"") && val.count >= 2 { val = String(val.dropFirst().dropLast()) }
            // RFC 2231 simple form: filename*=utf-8''name%20here
            if key.hasSuffix("*") {
                key.removeLast()
                if let quote = val.range(of: "''") {
                    let charset = String(val[..<quote.lowerBound])
                    let encoded = String(val[quote.upperBound...])
                    if let data = encoded.removingPercentEncoding?.data(using: .isoLatin1) {
                        val = Charset.decode(data, charset: charset)
                    } else {
                        val = encoded.removingPercentEncoding ?? encoded
                    }
                }
            }
            p[key] = EncodedWord.decode(val)
        }
        params = p
    }
}

// MARK: - RFC 2047 encoded words

public enum EncodedWord {
    public static func decode(_ input: String) -> String {
        guard input.contains("=?") else { return input }
        var output = ""
        var rest = Substring(input)
        var lastWasEncoded = false
        while let start = rest.range(of: "=?") {
            let before = rest[..<start.lowerBound]
            // Whitespace between two encoded words is dropped.
            if !(lastWasEncoded && before.allSatisfy({ $0.isWhitespace })) {
                output += before
            }
            let afterStart = rest[start.upperBound...]
            guard let q1 = afterStart.firstIndex(of: "?") else { output += rest[start.lowerBound...]; return output }
            let charset = String(afterStart[..<q1])
            let afterCharset = afterStart[afterStart.index(after: q1)...]
            guard let q2 = afterCharset.firstIndex(of: "?") else { output += rest[start.lowerBound...]; return output }
            let encoding = afterCharset[..<q2].uppercased()
            let textStart = afterCharset.index(after: q2)
            guard let end = afterCharset[textStart...].range(of: "?=") else { output += rest[start.lowerBound...]; return output }
            let text = String(afterCharset[textStart..<end.lowerBound])
            let lang = charset.split(separator: "*").first.map(String.init) ?? charset
            let data: Data
            if encoding == "B" {
                data = TransferEncoding.decodeBase64(text)
            } else {
                data = TransferEncoding.decodeQuotedPrintable(text, isHeader: true)
            }
            output += Charset.decode(data, charset: lang)
            rest = afterCharset[end.upperBound...]
            lastWasEncoded = true
        }
        output += rest
        return output
    }

    /// Encodes a header value only if it needs it.
    public static func encodeIfNeeded(_ text: String) -> String {
        if text.allSatisfy({ $0.isASCII }) { return text }
        let b64 = Data(text.utf8).base64EncodedString()
        return "=?UTF-8?B?\(b64)?="
    }
}

// MARK: - Addresses

public enum AddressParser {
    /// Parses "Name <a@b.com>, c@d.com, "Last, First" <e@f.com>".
    public static func parseList(_ raw: String?) -> [EmailAddress] {
        guard let raw, !raw.isEmpty else { return [] }
        var items: [String] = []
        var current = ""
        var inQuotes = false
        var angle = 0
        for ch in raw {
            switch ch {
            case "\"": inQuotes.toggle(); current.append(ch)
            case "<": angle += 1; current.append(ch)
            case ">": angle = max(0, angle - 1); current.append(ch)
            case ",", ";":
                if inQuotes || angle > 0 { current.append(ch) } else { items.append(current); current = "" }
            default: current.append(ch)
            }
        }
        items.append(current)
        return items.compactMap { parse($0) }
    }

    public static func parse(_ raw: String) -> EmailAddress? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let lt = trimmed.lastIndex(of: "<"), let gt = trimmed.lastIndex(of: ">"), lt < gt {
            let address = trimmed[trimmed.index(after: lt)..<gt].trimmingCharacters(in: .whitespaces)
            var name = trimmed[..<lt].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\"") && name.hasSuffix("\"") && name.count >= 2 { name = String(name.dropFirst().dropLast()) }
            name = name.replacingOccurrences(of: "\\\"", with: "\"")
            return EmailAddress(name: EncodedWord.decode(name), address: address)
        }
        // "a@b.com (Name)" legacy form.
        if let open = trimmed.firstIndex(of: "("), let close = trimmed.lastIndex(of: ")"), open < close {
            let address = trimmed[..<open].trimmingCharacters(in: .whitespaces)
            let name = trimmed[trimmed.index(after: open)..<close]
            return EmailAddress(name: EncodedWord.decode(String(name)), address: address)
        }
        guard trimmed.contains("@") else { return nil }
        return EmailAddress(address: trimmed)
    }

    public static func format(_ address: EmailAddress) -> String {
        guard !address.name.isEmpty else { return address.address }
        let name = EncodedWord.encodeIfNeeded(address.name)
        if name.hasPrefix("=?") { return "\(name) <\(address.address)>" }
        let escaped = name.replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\" <\(address.address)>"
    }
}

// MARK: - Dates

public enum MailDate {
    private static let formats = [
        "EEE, d MMM yyyy HH:mm:ss Z",
        "d MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm Z",
        "d MMM yyyy HH:mm Z",
        "EEE, d MMM yy HH:mm:ss Z",
        "dd-MMM-yyyy HH:mm:ss Z", // IMAP INTERNALDATE
    ]

    public static func parse(_ raw: String?) -> Date? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        // Strip trailing comments like "(UTC)" / "(PDT)".
        if let paren = s.firstIndex(of: "(") { s = s[..<paren].trimmingCharacters(in: .whitespaces) }
        s = s.replacingOccurrences(of: "  ", with: " ")
        // Named zones some senders still use.
        let zones = ["GMT": "+0000", "UT": "+0000", "UTC": "+0000", "EST": "-0500", "EDT": "-0400",
                     "CST": "-0600", "CDT": "-0500", "MST": "-0700", "MDT": "-0600", "PST": "-0800", "PDT": "-0700"]
        if let last = s.split(separator: " ").last, let off = zones[String(last)] {
            s = s.dropLast(last.count) + off
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    public static func format(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f.string(from: date)
    }
}

// MARK: - MIME bodies

public struct MIMEPart: Sendable {
    public var headers: MailHeaders
    public var body: String // raw, still transfer-encoded
    public var children: [MIMEPart]

    public var contentType: HeaderValue { HeaderValue(headers["content-type"] ?? "text/plain; charset=us-ascii") }

    public var isAttachment: Bool {
        let disp = HeaderValue(headers["content-disposition"] ?? "")
        if disp.value == "attachment" { return true }
        let type = contentType.value
        if !type.hasPrefix("text/") && !type.hasPrefix("multipart/") && !type.hasPrefix("message/") {
            return true
        }
        return disp.params["filename"] != nil && disp.value != "inline"
    }

    public var filename: String? {
        HeaderValue(headers["content-disposition"] ?? "").params["filename"] ?? contentType.params["name"]
    }

    public func decodedData() -> Data {
        let cte = (headers["content-transfer-encoding"] ?? "7bit").lowercased().trimmingCharacters(in: .whitespaces)
        switch cte {
        case "base64": return TransferEncoding.decodeBase64(body)
        case "quoted-printable": return TransferEncoding.decodeQuotedPrintable(body)
        default: return body.data(using: .utf8) ?? body.data(using: .isoLatin1) ?? Data()
        }
    }

    public func decodedText() -> String {
        Charset.decode(decodedData(), charset: contentType.params["charset"])
    }
}

public enum MIMEParser {
    /// Splits a raw message into headers + body.
    public static func split(_ raw: String) -> (headers: String, body: String) {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        if let r = normalized.range(of: "\n\n") {
            return (String(normalized[..<r.lowerBound]), String(normalized[r.upperBound...]))
        }
        return (normalized, "")
    }

    public static func parse(_ raw: String, depth: Int = 0) -> MIMEPart {
        let (h, b) = split(raw)
        let headers = MailHeaders(parsing: h)
        var part = MIMEPart(headers: headers, body: b, children: [])
        let type = part.contentType
        if depth < 8, type.value.hasPrefix("multipart/"), let boundary = type.params["boundary"], !boundary.isEmpty {
            part.children = splitMultipart(b, boundary: boundary).map { parse($0, depth: depth + 1) }
        } else if depth < 8, type.value == "message/rfc822" {
            part.children = [parse(b, depth: depth + 1)]
        }
        return part
    }

    static func splitMultipart(_ body: String, boundary: String) -> [String] {
        let delimiter = "--" + boundary
        var parts: [String] = []
        var current: [Substring] = []
        var inside = false
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines) // also a stray "\r"
            if trimmed == delimiter + "--" {
                if inside { parts.append(current.joined(separator: "\n")) }
                return parts
            }
            if trimmed == delimiter {
                if inside { parts.append(current.joined(separator: "\n")) }
                current = []
                inside = true
                continue
            }
            if inside { current.append(line) }
        }
        if inside && !current.isEmpty { parts.append(current.joined(separator: "\n")) }
        return parts
    }

    /// Walks the tree and pulls out the best plain text, html and attachments. Each attachment keeps its
    /// IMAP part number (the same numbering BODYSTRUCTURE uses) so just that file can be downloaded later.
    public static func extractBody(from raw: String) -> MessageBody {
        let root = parse(raw)
        var plain: String?
        var html: String?
        var attachments: [AttachmentInfo] = []
        forEachLeaf(root) { part, section in
            if part.isAttachment {
                let size = part.decodedData().count
                let cte = part.headers["content-transfer-encoding"]?.lowercased().trimmingCharacters(in: .whitespaces)
                attachments.append(AttachmentInfo(filename: part.filename ?? "Attachment", mimeType: part.contentType.value,
                                                  size: size, section: section, encoding: cte))
                return
            }
            switch part.contentType.value {
            case "text/plain": if plain == nil { plain = part.decodedText() }
            case "text/html": if html == nil { html = part.decodedText() }
            default: break
            }
        }
        let text = plain ?? html.map(HTMLText.toPlainText) ?? ""
        return MessageBody(plainText: text.trimmingCharacters(in: .whitespacesAndNewlines), html: html, attachments: attachments)
    }

    /// The decoded bytes of one attachment, found in a whole downloaded email by part number, or by name.
    public static func attachmentData(_ attachment: AttachmentInfo, in raw: String) -> Data? {
        var bySection: Data?
        var byName: Data?
        forEachLeaf(parse(raw)) { part, section in
            guard part.isAttachment else { return }
            if let s = attachment.section, s == section, bySection == nil { bySection = part.decodedData() }
            if byName == nil, (part.filename ?? "Attachment") == attachment.filename { byName = part.decodedData() }
        }
        return bySection ?? byName
    }

    /// Visits every leaf part with its IMAP section number: "1" for a single-part email, "2", "1.2"…
    /// inside multiparts; parts of an attached email are numbered under that email's own number.
    static func forEachLeaf(_ root: MIMEPart, _ visit: (MIMEPart, String) -> Void) {
        func children(of part: MIMEPart, prefix: String) {
            for (i, child) in part.children.enumerated() {
                walk(child, section: prefix.isEmpty ? "\(i + 1)" : "\(prefix).\(i + 1)")
            }
        }
        func walk(_ part: MIMEPart, section: String) {
            if part.contentType.value == "message/rfc822", let inner = part.children.first {
                if inner.contentType.value.hasPrefix("multipart/"), !inner.children.isEmpty {
                    children(of: inner, prefix: section)
                } else {
                    walk(inner, section: section + ".1")
                }
            } else if part.contentType.value.hasPrefix("multipart/"), !part.children.isEmpty {
                children(of: part, prefix: section)
            } else {
                visit(part, section.isEmpty ? "1" : section)
            }
        }
        walk(root, section: "")
    }

    /// Quick preview text from a partial body (first couple of KB).
    public static func snippet(headers: MailHeaders, partialBody: String, limit: Int = 180) -> String {
        var raw = ""
        for f in headers.fields { raw += "\(f.name): \(f.value)\n" }
        raw += "\n" + partialBody
        let body = extractBody(from: raw).plainText
        return makeSnippet(body, limit: limit)
    }

    /// Plain text kept on the device for search (first ~4,000 characters, whitespace collapsed).
    public static func searchText(headers: MailHeaders, partialBody: String, limit: Int = 4000) -> String {
        var raw = ""
        for f in headers.fields { raw += "\(f.name): \(f.value)\n" }
        raw += "\n" + partialBody
        let body = extractBody(from: raw).plainText
        let collapsed = body.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(collapsed.prefix(limit))
    }

    public static func makeSnippet(_ text: String, limit: Int = 180) -> String {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix(">") }
        let joined = lines.joined(separator: " ")
        let collapsed = joined.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

// MARK: - HTML → text

public enum HTMLText {
    public static func toPlainText(_ html: String) -> String {
        var s = html
        // Drop head/style/script blocks entirely.
        for tag in ["style", "script", "head", "title"] {
            s = removeBlocks(s, tag: tag)
        }
        s = keepLinks(s)
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</(p|div|tr|h[1-6]|li|table)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        // Collapse runs of blank lines and spaces.
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }).joined(separator: " ")
        }
        var out: [String] = []
        for line in lines {
            if line.isEmpty && (out.last?.isEmpty ?? true) { continue }
            out.append(line)
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let anchor = try! NSRegularExpression(
        pattern: #"<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))[^>]*>([\s\S]*?)</a\s*>"#,
        options: [.caseInsensitive])

    /// Keeps each web link's address: `<a href="https://…">Reset Password</a>` becomes
    /// "[Reset Password](https://…)", which the reading view shows as a tappable link.
    /// Links with no words (logos, images) are left as nothing.
    static func keepLinks(_ html: String) -> String {
        let ns = html as NSString
        var out = ""
        var cursor = 0
        for m in anchor.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            cursor = m.range.location + m.range.length
            var href = ""
            for g in 1...3 where m.range(at: g).location != NSNotFound { href = ns.substring(with: m.range(at: g)) }
            href = decodeEntities(href).trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ")", with: "%29")
            var label = ns.substring(with: m.range(at: 4))
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            label = decodeEntities(label)
                .replacingOccurrences(of: "(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            let lower = href.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://"), !href.contains(" ") else {
                out += label
                continue
            }
            if label.isEmpty { continue }
            if label == href || label.lowercased().hasPrefix("http") {
                out += " \(href) "
            } else {
                out += "[\(label.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: ""))](\(href))"
            }
        }
        out += ns.substring(from: cursor)
        return out
    }

    static func removeBlocks(_ s: String, tag: String) -> String {
        s.replacingOccurrences(of: "<\(tag)[^>]*>[\\s\\S]*?</\(tag)>", with: "", options: [.regularExpression, .caseInsensitive])
    }

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let named: [String: String] = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
                                       "&#39;": "'", "&apos;": "'", "&rsquo;": "’", "&lsquo;": "‘", "&ldquo;": "“",
                                       "&rdquo;": "”", "&hellip;": "…", "&mdash;": "—", "&ndash;": "–", "&copy;": "©",
                                       "&reg;": "®", "&trade;": "™", "&zwnj;": "", "&zwj;": ""]
        var out = s
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        // Numeric entities.
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);") else { return out }
        let ns = out as NSString
        var result = ""
        var last = 0
        for m in regex.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let code = ns.substring(with: m.range(at: 1))
            let value = code.hasPrefix("x") || code.hasPrefix("X") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            if let v = value, let scalar = UnicodeScalar(v) { result += String(Character(scalar)) }
            last = m.range.location + m.range.length
        }
        result += ns.substring(from: last)
        return result
    }
}
