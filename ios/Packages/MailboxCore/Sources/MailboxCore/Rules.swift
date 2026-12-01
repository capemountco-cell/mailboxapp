import Foundation

/// A user's email rule, in the spirit of BlackBerry's E-Mail Rules:
/// "when an email is from X / has Y in the subject / has an attachment, then put it here, mark it read,
/// don't notify me…". Rules run top to bottom on every new email.
public struct MailRule: Codable, Identifiable, Hashable, Sendable {
    public enum Place: String, Codable, CaseIterable, Sendable { case keep, inbox, newsletters, noise, archive, trash }
    public enum Notify: String, Codable, CaseIterable, Sendable { case usual, never, always }
    public enum Attachment: String, Codable, CaseIterable, Sendable { case any, with, without }
    public enum Basis: Sendable { case sender, subject, both }

    public var id = UUID()
    public var name: String
    public var enabled = true
    /// Address, part of a name, or "@domain.com". Empty = anyone.
    public var from = ""
    /// Words the subject must contain. Empty = any subject.
    public var subject = ""
    public var attachment: Attachment = .any
    public var place: Place = .keep
    public var markRead = false
    public var important = false
    public var notify: Notify = .usual
    public var stopOthers = true
    /// Only during sale seasons: nil = any time, "any" = any sale season, else one season's id.
    public var during: String? = nil
    /// How many emails this rule has caught.
    public var hits = 0

    public init(name: String, from: String = "", subject: String = "", attachment: Attachment = .any,
                place: Place = .keep, markRead: Bool = false, important: Bool = false,
                notify: Notify = .usual, stopOthers: Bool = true) {
        self.name = name
        self.from = from
        self.subject = subject
        self.attachment = attachment
        self.place = place
        self.markRead = markRead
        self.important = important
        self.notify = notify
        self.stopOthers = stopOthers
    }

    /// A rule needs at least one condition, so it can never catch every email by accident.
    public var hasCondition: Bool {
        !from.trimmingCharacters(in: .whitespaces).isEmpty
            || !subject.trimmingCharacters(in: .whitespaces).isEmpty
            || attachment != .any
    }

    /// A rule must also do something.
    public var hasAction: Bool { place != .keep || markRead || important || notify != .usual }

    public func matches(_ m: MailMessage) -> Bool {
        guard enabled, hasCondition else { return false }
        let f = from.trimmingCharacters(in: .whitespaces).lowercased()
        if !f.isEmpty {
            let address = m.from.address.lowercased()
            let ok: Bool
            if f.hasPrefix("@") {
                let domain = String(f.dropFirst())
                ok = address.hasSuffix("@" + domain) || address.hasSuffix("." + domain)
            } else {
                ok = address.contains(f) || m.from.name.lowercased().contains(f)
            }
            if !ok { return false }
        }
        let s = subject.trimmingCharacters(in: .whitespaces).lowercased()
        if !s.isEmpty && !m.subject.lowercased().contains(s) { return false }
        switch attachment {
        case .any: break
        case .with: if !m.hasAttachments { return false }
        case .without: if m.hasAttachments { return false }
        }
        if let during {
            let region = SaleCalendar.region
            if during == "any" {
                if !SaleCalendar.anySeason(at: m.date, region: region) { return false }
            } else if let season = SaleCalendar.seasons(for: region).first(where: { $0.id == during }) {
                if !season.contains(m.date) { return false }
            } else {
                return false
            }
        }
        return true
    }

    /// One plain line, e.g. "From @substack.com → Noise, mark read".
    public var summary: String {
        var when: [String] = []
        if !from.isEmpty { when.append("From \(from)") }
        if !subject.isEmpty { when.append("Subject has “\(subject)”") }
        if attachment == .with { when.append("With attachment") }
        if attachment == .without { when.append("No attachment") }
        if let during {
            when.append(during == "any" ? "During sale seasons"
                        : "During " + (SaleCalendar.seasons(for: SaleCalendar.region).first { $0.id == during }?.title ?? "a sale season"))
        }
        var then: [String] = []
        switch place {
        case .keep: break
        case .inbox: then.append("Inbox")
        case .newsletters: then.append("Newsletters")
        case .noise: then.append("Noise")
        case .archive: then.append("Archive")
        case .trash: then.append("Trash")
        }
        if markRead { then.append("mark read") }
        if important { then.append("important") }
        if notify == .never { then.append("don’t notify") }
        if notify == .always { then.append("always notify") }
        let w = when.isEmpty ? "Any email" : when.joined(separator: ", ")
        return then.isEmpty ? w : "\(w) → \(then.joined(separator: ", "))"
    }

    /// "Base rule on: sender / subject / both" from an email.
    public static func from(_ m: MailMessage, basis: Basis) -> MailRule {
        let sender = m.from.address.lowercased()
        let subj = m.subject.trimmingCharacters(in: .whitespaces)
        switch basis {
        case .sender:
            return MailRule(name: m.from.displayName, from: sender)
        case .subject:
            return MailRule(name: subj.isEmpty ? "Subject rule" : String(subj.prefix(40)), subject: subj)
        case .both:
            return MailRule(name: m.from.displayName, from: sender, subject: subj)
        }
    }
}

/// What the rules decided for one email.
public struct RuleOutcome: Equatable, Sendable {
    public var place: MailRule.Place = .keep
    public var markRead = false
    public var important = false
    public var notify: MailRule.Notify = .usual
    public var matched: [UUID] = []
    public init() {}
}

public enum RuleEngine {
    /// Runs the rules top to bottom. Later rules only add to earlier ones, unless a rule says "stop".
    /// Returns nil when no rule matched.
    public static func evaluate(_ rules: [MailRule], for m: MailMessage) -> RuleOutcome? {
        var out = RuleOutcome()
        for rule in rules where rule.matches(m) {
            out.matched.append(rule.id)
            if rule.place != .keep && out.place == .keep { out.place = rule.place }
            if rule.markRead { out.markRead = true }
            if rule.important { out.important = true }
            if rule.notify != .usual && out.notify == .usual { out.notify = rule.notify }
            if rule.stopOthers { break }
        }
        return out.matched.isEmpty ? nil : out
    }
}

/// Suggests the words a sender's "real" emails share, for "Keep only issues like this".
public enum RuleSuggester {
    /// The leading words before a number, "#" or ":" ("Issue 113: Black Friday roundup" → "Issue"),
    /// picked as the one most of the given subjects share. Falls back to the latest subject's first word.
    public static func subjectKey(_ subjects: [String]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for s in subjects {
            guard let lead = leadingWords(s), lead.count >= 3 else { continue }
            if counts[lead] == nil { order.append(lead) }
            counts[lead, default: 0] += 1
        }
        if let best = order.max(by: { (counts[$0] ?? 0) < (counts[$1] ?? 0) }), (counts[best] ?? 0) >= 2 || subjects.count == 1 {
            return best
        }
        let first = subjects.first?.split(separator: " ").first.map(String.init) ?? ""
        return first.trimmingCharacters(in: .punctuationCharacters)
    }

    static func leadingWords(_ subject: String) -> String? {
        var words: [String] = []
        for raw in subject.split(separator: " ") {
            let w = String(raw)
            if w.first?.isNumber == true || w.hasPrefix("#") || w.hasPrefix("№") { break }
            let trimmed = w.trimmingCharacters(in: CharacterSet(charactersIn: ":|-–—"))
            if !trimmed.isEmpty { words.append(trimmed) }
            if w.hasSuffix(":") || w.hasSuffix("|") || words.count == 3 { break }
        }
        let joined = words.joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }
}
