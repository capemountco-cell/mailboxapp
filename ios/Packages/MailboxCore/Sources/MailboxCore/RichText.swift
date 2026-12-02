import Foundation

/// A stretch of text with the same formatting, as typed in New email.
public struct RichRun: Codable, Sendable, Equatable {
    public var text: String
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var link: String?

    public init(_ text: String, bold: Bool = false, italic: Bool = false, underline: Bool = false, link: String? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.link = link
    }

    public var isPlain: Bool { !bold && !italic && !underline && (link ?? "").isEmpty }
}

/// Turns formatted text into the HTML part of an email.
public enum RichText {
    /// Lines that start with this are shown as a bulleted list.
    public static let bullet = "• "

    public static func plainText(_ runs: [RichRun]) -> String { runs.map(\.text).joined() }

    /// True when there's anything plain text can't show (bold, italic, underline or a link).
    public static func hasFormatting(_ runs: [RichRun]) -> Bool { runs.contains { !$0.isPlain && !$0.text.isEmpty } }

    /// HTML for the formatted text, then the earlier email (plain text) when replying or forwarding.
    public static func html(_ runs: [RichRun], quoted: String = "") -> String {
        // Split runs into lines, keeping each line's pieces.
        var lines: [[RichRun]] = [[]]
        for run in runs {
            let parts = run.text.components(separatedBy: "\n")
            for (i, part) in parts.enumerated() {
                if i > 0 { lines.append([]) }
                if !part.isEmpty {
                    var r = run
                    r.text = part
                    lines[lines.count - 1].append(r)
                }
            }
        }
        var out = ""
        var inList = false
        for (i, line) in lines.enumerated() {
            var pieces = line
            let isItem = plainText(pieces).hasPrefix(bullet)
            if isItem { pieces = dropPrefix(bullet.count, from: pieces) }
            if isItem && !inList { out += "<ul style=\"margin:0 0 0 1.2em;padding:0\">"; inList = true }
            if !isItem && inList { out += "</ul>"; inList = false }
            let inner = pieces.map(span).joined()
            if isItem {
                out += "<li>\(inner)</li>"
            } else {
                out += inner
                // A line break, unless a list starts on the next line (the list starts its own line).
                if i < lines.count - 1, !plainText(lines[i + 1]).hasPrefix(bullet) { out += "<br>" }
            }
        }
        if inList { out += "</ul>" }
        var quotedHTML = ""
        if !quoted.isEmpty {
            quotedHTML = escape(quoted).replacingOccurrences(of: "\n", with: "<br>")
        }
        return "<div style=\"font-family:-apple-system,Helvetica,Arial,sans-serif;font-size:15px;line-height:1.45\">"
            + out + quotedHTML + "</div>"
    }

    private static func span(_ r: RichRun) -> String {
        var s = escape(r.text)
        if r.underline { s = "<u>\(s)</u>" }
        if r.italic { s = "<i>\(s)</i>" }
        if r.bold { s = "<b>\(s)</b>" }
        if let link = r.link, let safe = safeLink(link) { s = "<a href=\"\(escape(safe))\">\(s)</a>" }
        return s
    }

    /// Only web and email links; anything else (javascript: and the like) is left as text.
    public static func safeLink(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let lower = t.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("mailto:") { return t }
        if lower.contains(":") { return nil }
        if t.contains("@") && !t.contains("/") { return "mailto:" + t }
        return "https://" + t
    }

    private static func dropPrefix(_ count: Int, from runs: [RichRun]) -> [RichRun] {
        var left = count
        var result: [RichRun] = []
        for var r in runs {
            if left > 0 {
                let n = min(left, r.text.count)
                r.text = String(r.text.dropFirst(n))
                left -= n
            }
            if !r.text.isEmpty { result.append(r) }
        }
        return result
    }

    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Joins neighbouring runs with the same formatting.
    public static func merged(_ runs: [RichRun]) -> [RichRun] {
        var out: [RichRun] = []
        for r in runs where !r.text.isEmpty {
            if var last = out.last, last.bold == r.bold, last.italic == r.italic, last.underline == r.underline, last.link == r.link {
                last.text += r.text
                out[out.count - 1] = last
            } else {
                out.append(r)
            }
        }
        return out
    }
}
