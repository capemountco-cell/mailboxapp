import Foundation

/// The few things worth knowing at a glance, pulled from an email's own words on the device:
/// a sign-in code, an amount and when it's due, when a package arrives, a deadline to sign.
/// No model and nothing sent anywhere: just careful pattern matching. Returns at most three short lines.
public enum KeyFacts {
    public static func extract(subject: String, text: String) -> [String] {
        let body = String(text.prefix(4000))
        let all = subject + "\n" + body
        var facts: [String] = []
        if let c = code(in: all) { facts.append("Code \(c)") }
        if let s = signBy(in: all) { facts.append("Sign by \(s)") }
        if let d = delivery(in: all) { facts.append(d) }
        if let m = money(in: all) { facts.append(m) }
        var seen = Set<String>()
        return facts.filter { seen.insert($0.lowercased()).inserted }.prefix(3).map { $0 }
    }

    // MARK: Pieces

    /// "Your code is 482913", "482913 is your verification code", "PIN: 4821".
    static func code(in s: String) -> String? {
        let patterns = [
            #"(?i)\b(?:code|passcode|pin|otp|one[- ]time password)\b[^0-9\n]{0,24}?\b(\d{4,8})\b"#,
            #"(?i)\b(\d{4,8})\b[^0-9\n]{0,12}\bis your\b[^.\n]{0,30}\b(?:code|passcode|pin)\b"#,
        ]
        for p in patterns {
            if let g = first(p, in: s), !looksLikeYear(g) { return g }
        }
        return nil
    }

    /// "Please sign by Friday", "signature required by Dec 12".
    static func signBy(in s: String) -> String? {
        let p = #"(?i)\bsign(?:ature|ed)?\b[^.\n]{0,40}?\bby\s+((?:mon|tues|wednes|thurs|fri|satur|sun)day|today|tomorrow|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+\d{1,2})"#
        return first(p, in: s).map(tidyDay)
    }

    /// "Arrives Thursday", "Out for delivery", "Delivered".
    static func delivery(in s: String) -> String? {
        if first(#"(?i)\b(out for delivery)\b"#, in: s) != nil { return "Out for delivery" }
        let when = #"((?:mon|tues|wednes|thurs|fri|satur|sun)day|today|tomorrow|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+\d{1,2})"#
        if let d = first(#"(?i)\b(?:arriv(?:es|ing)|expected|estimated delivery|delivery (?:date|by)|will be delivered)\b[^.\n]{0,24}?\b"# + when, in: s) {
            return "Arrives \(tidyDay(d))"
        }
        if first(#"(?i)(\b(?:has been|was) delivered\b|\byour (?:package|order|parcel) (?:has been |was )?delivered\b)"#, in: s) != nil {
            return "Delivered"
        }
        return nil
    }

    /// "$84.20 due Dec 12", or "Total $84.20" on a receipt.
    static func money(in s: String) -> String? {
        let amount = #"((?:[$€£]\s?\d{1,3}(?:,\d{3})*(?:\.\d{2})?)|(?:\d{1,3}(?:,\d{3})*\.\d{2}\s?(?:USD|EUR|GBP)))"#
        let day = #"((?:mon|tues|wednes|thurs|fri|satur|sun)day|today|tomorrow|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+\d{1,2}|\d{1,2}/\d{1,2}(?:/\d{2,4})?)"#
        // Amount first, then "due …".
        if let m = match(#"(?i)"# + amount + #"[^.\n]{0,40}?\bdue\b(?:\s+(?:on|by|date))?:?\s+"# + day, in: s), m.count == 2 {
            return "\(tidyAmount(m[0])) due \(tidyDay(m[1]))"
        }
        // "Due Dec 12 … $84.20" / "Amount due: $84.20".
        if let m = match(#"(?i)\bdue\b(?:\s+(?:on|by|date))?:?\s+"# + day + #"[^\n]{0,60}?"# + amount, in: s), m.count == 2 {
            return "\(tidyAmount(m[1])) due \(tidyDay(m[0]))"
        }
        if let a = first(#"(?i)\b(?:amount due|balance due|minimum (?:payment )?due)\b[^0-9$€£\n]{0,12}"# + amount, in: s) {
            return "\(tidyAmount(a)) due"
        }
        if let a = first(#"(?i)\b(?:total|order total|amount charged|you paid|charged|payment of|grand total)\b[^0-9$€£\n]{0,16}"# + amount, in: s) {
            return "Total \(tidyAmount(a))"
        }
        return nil
    }

    // MARK: Helpers

    private static func match(_ pattern: String, in s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var out: [String] = []
        for i in 1..<m.numberOfRanges {
            let r = m.range(at: i)
            if r.location != NSNotFound { out.append(ns.substring(with: r)) }
        }
        return out
    }

    private static func first(_ pattern: String, in s: String) -> String? {
        match(pattern, in: s)?.first
    }

    private static func looksLikeYear(_ s: String) -> Bool {
        guard s.count == 4, let n = Int(s) else { return false }
        return (1990...2099).contains(n)
    }

    private static func tidyAmount(_ s: String) -> String {
        s.replacingOccurrences(of: " ", with: "")
    }

    /// "friday" → "Friday", "dec. 12" → "Dec 12".
    private static func tidyDay(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: ".", with: "")
            .split(separator: " ").map(String.init)
        guard let head = cleaned.first else { return s }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let lower = head.lowercased()
        if let m = months.first(where: { lower.hasPrefix($0) }), cleaned.count > 1 {
            return m.prefix(1).uppercased() + m.dropFirst() + " " + cleaned[1]
        }
        return head.prefix(1).uppercased() + head.dropFirst().lowercased() + (cleaned.count > 1 ? " " + cleaned[1...].joined(separator: " ") : "")
    }
}

/// Learns from what you do, on the device: a sender whose emails you never open drifts to Noise.
public enum SenderHabits {
    /// Senders with at least `minCount` emails spread over `minDays` days, none of them ever opened.
    /// People you've written to, starred mail and money/security alerts never count.
    public static func neverOpened(_ messages: [MailMessage], contacts: Set<String>,
                                   minCount: Int = 6, minDays: Double = 14) -> Set<String> {
        var byKey: [String: (count: Int, opened: Bool, first: Date, last: Date, protected: Bool)] = [:]
        for m in messages where m.folder != .sent && m.folder != .spam {
            let key = m.from.address.lowercased()
            guard !key.isEmpty else { continue }
            var e = byKey[key] ?? (0, false, m.date, m.date, false)
            e.count += 1
            if m.isRead { e.opened = true }
            if m.isFlagged || m.category == .alert || m.category == .important { e.protected = true }
            e.first = min(e.first, m.date)
            e.last = max(e.last, m.date)
            byKey[key] = e
        }
        var out = Set<String>()
        for (key, e) in byKey where e.count >= minCount && !e.opened && !e.protected && !contacts.contains(key) {
            if e.last.timeIntervalSince(e.first) >= minDays * 86_400 { out.insert(key) }
        }
        return out
    }
}
