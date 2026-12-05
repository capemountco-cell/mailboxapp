import Foundation

/// Turns the plain-text version of an email into tidy, readable blocks:
/// headings, paragraphs with clean links, standalone codes and dividers.
/// It removes the clutter plain-text emails carry (tracking links, "Logo" placeholders,
/// rows of asterisks) and joins lines that were hard-wrapped mid-sentence.
public enum ReadableText {
    public struct Run: Equatable, Sendable {
        public var text: String
        public var url: URL?
        public init(_ text: String, url: URL? = nil) {
            self.text = text
            self.url = url
        }
    }

    public enum Block: Equatable, Sendable {
        case heading(String)
        case paragraph([Run])
        case list([[Run]])
        case code(String)
        case divider
        /// The small print at the bottom: legal links, social links, the sender's address.
        /// Each item is one line; links that sat on their own lines are gathered onto one line.
        case footer([[Run]])
    }

    public static func blocks(from raw: String) -> [Block] {
        let text = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        var lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }

        // A line sandwiched between rows of ***** / ----- / ===== is a heading.
        var headingLines = Set<Int>()
        for i in lines.indices where i > 0 && i < lines.count - 1 {
            if isRule(lines[i - 1]) && isRule(lines[i + 1]) && !lines[i].isEmpty && !isRule(lines[i]) {
                headingLines.insert(i)
            }
        }
        // Group into paragraphs at blank lines and rules.
        var groups: [(lines: [String], heading: Bool)] = []
        var current: [String] = []
        func flush() {
            if !current.isEmpty { groups.append((current, false)) }
            current = []
        }
        for (i, line) in lines.enumerated() {
            if headingLines.contains(i) {
                flush()
                groups.append(([line], true))
            } else if line.isEmpty || isRule(line) {
                flush()
            } else {
                current.append(line)
            }
        }
        flush()
        lines = []

        var out: [Block] = []
        for group in groups {
            if group.heading {
                out.append(.heading(clean(group.lines.joined(separator: " "))))
                continue
            }
            // Lists keep their lines; everything else is unwrapped into one flowing paragraph.
            if group.lines.allSatisfy(isListItem) {
                out.append(.list(group.lines.map { runs(clean(stripBullet($0))) }))
                continue
            }
            let joined = clean(group.lines.joined(separator: " "))
            if joined.isEmpty { continue }
            if isCode(joined) {
                out.append(.code(joined))
                continue
            }
            let r = runs(joined)
            // Drop image placeholders such as "Lovable Logo ( https://… )".
            if r.count == 1, r[0].url != nil, r[0].text.lowercased().hasSuffix("logo") { continue }
            if r.allSatisfy({ $0.text.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            if r.count == 1, r[0].url == nil, isHeadingLike(joined) {
                out.append(.heading(joined))
            } else {
                out.append(.paragraph(r))
            }
        }
        return gatherFooter(out)
    }

    // MARK: - Footer

    private static let footerWords = [
        "unsubscribe", "©", "(c)", "copyright", "all rights reserved", "privacy policy", "terms of service",
        "email preferences", "inc", "incorporated", "llc", "ltd", "gmbh", "corporation",
        "street", "ave", "avenue", "suite", "blvd", "usa", "you received this", "view in browser",
        "twitter", "instagram", "facebook", "youtube", "linkedin", "tiktok",
    ]

    /// Footer lines are short and are either only links, or carry small-print words
    /// (company name, address, unsubscribe, ©, social networks).
    static func isFooterLike(_ block: Block) -> Bool {
        let runs: [Run]
        switch block {
        case .paragraph(let r): runs = r
        case .heading(let h): runs = [Run(h)]
        case .divider: return true
        default: return false
        }
        let text = runs.map(\.text).joined()
        guard text.count <= 220, !text.hasSuffix("?") else { return false }
        let plain = runs.filter { $0.url == nil }.map(\.text).joined()
        let linkOnly = runs.contains { $0.url != nil }
            && plain.allSatisfy { !($0.isLetter || $0.isNumber) }
        if linkOnly { return true }
        let words = Set(text.lowercased()
            .split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "©" || $0 == ".") })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) })
        let lower = text.lowercased()
        return footerWords.contains { w in w.contains(" ") || w == "©" ? lower.contains(w) : words.contains(w) }
    }

    /// Moves the run of footer-like blocks at the end of an email into one `.footer` block.
    static func gatherFooter(_ blocks: [Block]) -> [Block] {
        var start = blocks.count
        while start > 0, isFooterLike(blocks[start - 1]) { start -= 1 }
        // Leave short emails alone, and never turn the whole email into a footer.
        guard start < blocks.count, start > 0 else { return blocks }
        var lines: [[Run]] = []
        var pendingLinks: [Run] = []
        func flushLinks() {
            if !pendingLinks.isEmpty { lines.append(pendingLinks); pendingLinks = [] }
        }
        for block in blocks[start...] {
            let runs: [Run]
            switch block {
            case .paragraph(let r): runs = r
            case .heading(let h): runs = [Run(h)]
            default: continue
            }
            let links = runs.filter { $0.url != nil }
            let plain = runs.filter { $0.url == nil }.map(\.text).joined()
            if !links.isEmpty, plain.allSatisfy({ !($0.isLetter || $0.isNumber) }) {
                for l in links {
                    if !pendingLinks.isEmpty { pendingLinks.append(Run("  ·  ")) }
                    pendingLinks.append(l)
                }
            } else {
                flushLinks()
                lines.append(runs)
            }
        }
        flushLinks()
        return Array(blocks[..<start]) + (lines.isEmpty ? [] : [.footer(lines)])
    }

    // MARK: - Pieces

    static func isRule(_ line: String) -> Bool {
        line.count >= 3 && line.allSatisfy { "*-=_~#".contains($0) }
    }

    static func isListItem(_ line: String) -> Bool {
        if line.hasPrefix("- ") || line.hasPrefix("• ") || line.hasPrefix("* ") { return true }
        if let dot = line.firstIndex(of: "."), dot != line.startIndex,
           line[line.startIndex..<dot].allSatisfy(\.isNumber), line[line.index(after: dot)...].hasPrefix(" ") { return true }
        return false
    }

    static func stripBullet(_ line: String) -> String {
        for p in ["- ", "• ", "* "] where line.hasPrefix(p) { return String(line.dropFirst(p.count)) }
        return line
    }

    /// A one-time code on its own line: 4–10 characters, digits (optionally with letters, spaces or dashes).
    static func isCode(_ s: String) -> Bool {
        let compact = s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        guard (4...10).contains(compact.count), compact.contains(where: \.isNumber) else { return false }
        return compact.allSatisfy { $0.isNumber || ($0.isLetter && $0.isUppercase) }
    }

    /// Short, unpunctuated lines like "Verification code" read best as small headings.
    static func isHeadingLike(_ s: String) -> Bool {
        guard s.count <= 48, let last = s.last else { return false }
        if ".!?:,;)".contains(last) { return false }
        return s.split(separator: " ").count <= 6
    }

    /// Collapses runs of spaces.
    static func clean(_ s: String) -> String {
        s.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
    }

    private static let labelledLink = try! NSRegularExpression(
        pattern: #"([^()\n]{1,80}?)\s*\(\s*(https?://[^\s)]+)\s*\)"#)
    private static let bareLink = try! NSRegularExpression(pattern: #"https?://[^\s)<>]+"#)

    /// Links kept from a designed email: "[Reset Password](https://…)".
    private static let markedLink = try! NSRegularExpression(
        pattern: #"\[([^\[\]\n]{1,200})\]\((https?://[^\s()]+)\)"#)

    /// Splits a paragraph into text and links. "[Reset Password](https://…)" and "Terms ( https://… )"
    /// become links named by their words; a bare address shows as its short host and path.
    static func runs(_ s: String) -> [Run] {
        let ns = s as NSString
        var pieces: [Run] = []
        var cursor = 0
        for m in markedLink.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                pieces += labelledRuns(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            let label = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let url = tidy(ns.substring(with: m.range(at: 2)))
            if !label.isEmpty { pieces.append(Run(label, url: url)) }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { pieces += labelledRuns(ns.substring(from: cursor)) }
        return merge(pieces)
    }

    private static func labelledRuns(_ s: String) -> [Run] {
        var out: [Run] = []
        let ns = s as NSString
        var cursor = 0
        for m in labelledLink.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor {
                out += bareRuns(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            var label = ns.substring(with: m.range(at: 1))
            // Separators before a link ("Terms | Privacy") stay plain text, not part of the link.
            var lead = ""
            while let c = label.first, !(c.isLetter || c.isNumber) { lead.append(c); label.removeFirst() }
            label = label.trimmingCharacters(in: .whitespaces)
            if !lead.isEmpty { out.append(Run(lead)) }
            let url = tidy(ns.substring(with: m.range(at: 2)))
            if !label.isEmpty { out.append(Run(label, url: url)) }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out += bareRuns(ns.substring(from: cursor)) }
        return out
    }

    /// Merges neighbouring plain runs and keeps single spaces between pieces.
    private static func merge(_ out: [Run]) -> [Run] {
        var merged: [Run] = []
        for r in out {
            if let last = merged.last, last.url == nil, r.url == nil {
                merged[merged.count - 1].text += r.text
            } else {
                if let last = merged.last, !last.text.hasSuffix(" "), r.url != nil, last.url != nil {
                    merged.append(Run(" "))
                }
                merged.append(r)
            }
        }
        return merged
    }

    private static func bareRuns(_ s: String) -> [Run] {
        var out: [Run] = []
        let ns = s as NSString
        var cursor = 0
        for m in bareLink.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > cursor { out.append(Run(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))) }
            let raw = ns.substring(with: m.range)
            if let url = tidy(raw) { out.append(Run(shortName(url), url: url)) } else { out.append(Run(raw)) }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length { out.append(Run(ns.substring(from: cursor))) }
        return out
    }

    /// Removes tracking parameters (utm_*, fbclid, gclid, mc_*) from a link.
    static func tidy(_ raw: String) -> URL? {
        guard var comps = URLComponents(string: raw) else { return URL(string: raw) }
        if let items = comps.queryItems {
            let kept = items.filter { item in
                let n = item.name.lowercased()
                return !(n.hasPrefix("utm_") || n == "fbclid" || n == "gclid" || n.hasPrefix("mc_") || n == "_hsenc" || n == "_hsmi")
            }
            comps.queryItems = kept.isEmpty ? nil : kept
        }
        return comps.url
    }

    /// "lovable.dev/terms" instead of the whole address.
    static func shortName(_ url: URL) -> String {
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let path = url.path == "/" ? "" : url.path
        let name = host + path
        return name.count > 42 ? String(name.prefix(40)) + "…" : name
    }
}
