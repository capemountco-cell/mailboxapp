import Foundation

/// What the person is looking for, understood from a plain-English description.
/// Filled by the on-device reader instantly, and refined by the smart reader when available.
public struct SearchQuery: Codable, Sendable, Equatable {
    public var from: [String] = []
    public var to: [String] = []
    public var keywords: [String] = []
    /// Related words that also count, scored a little lower ("lease" → "rental").
    public var related: [String] = []
    public var dateFrom: Date?
    public var dateTo: Date?
    public var hasAttachment: Bool?
    /// File kinds: "pdf", "image", "spreadsheet", "document", "presentation", "archive", "video", "audio", or an extension.
    public var fileTypes: [String] = []
    public var unread: Bool?
    public var starred: Bool?
    public var folder: MailFolder?
    /// The words the person typed (for display and fallback).
    public var text: String = ""

    public init() {}

    public var isEmpty: Bool {
        from.isEmpty && to.isEmpty && keywords.isEmpty && dateFrom == nil && dateTo == nil && hasAttachment == nil
            && fileTypes.isEmpty && unread == nil && starred == nil && folder == nil
    }

    /// Builds a query from the smart reader's JSON (dates as "yyyy-MM-dd", end date inclusive).
    public static func fromServer(_ s: [String: Any], text: String, timeZone: TimeZone = .current) -> SearchQuery {
        var q = SearchQuery()
        q.text = text
        let strings: (String) -> [String] = { key in
            ((s[key] as? [Any]) ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        }
        q.from = strings("from"); q.to = strings("to"); q.keywords = strings("keywords"); q.related = strings("related")
        q.fileTypes = strings("fileTypes")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        if let a = s["dateFrom"] as? String { q.dateFrom = f.date(from: a) }
        if let b = s["dateTo"] as? String, let d = f.date(from: b) { q.dateTo = d.addingTimeInterval(86_400) }
        if let v = s["hasAttachment"] as? Bool, v { q.hasAttachment = true }
        if !q.fileTypes.isEmpty { q.hasAttachment = true }
        if let v = s["unread"] as? Bool, v { q.unread = true }
        if let v = s["starred"] as? Bool, v { q.starred = true }
        if let folder = s["folder"] as? String { q.folder = MailFolder(rawValue: folder) }
        return q
    }

    /// Short labels shown as chips ("From Jordan", "October", "PDF", "\"lease\"").
    public func chips(calendar: Calendar = .current) -> [String] {
        var out: [String] = []
        out += from.map { "From \($0.capitalizedName)" }
        out += to.map { "To \($0.capitalizedName)" }
        if let d = SearchQuery.dateLabel(from: dateFrom, to: dateTo, calendar: calendar) { out.append(d) }
        out += fileTypes.map { $0.count <= 4 ? $0.uppercased() : $0.capitalized }
        if hasAttachment == true && fileTypes.isEmpty { out.append("Has attachment") }
        if unread == true { out.append("Unread") }
        if starred == true { out.append("Starred") }
        if let folder { out.append("In \(folder.title)") }
        out += keywords.map { "\u{201C}\($0)\u{201D}" }
        return out
    }

    static func dateLabel(from: Date?, to: Date?, calendar: Calendar) -> String? {
        guard from != nil || to != nil else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = calendar.timeZone
        if let a = from, let b = to {
            let comps = calendar.dateComponents([.day], from: a, to: b)
            f.dateFormat = "MMMM yyyy"
            if calendar.component(.day, from: a) == 1, let d = comps.day, (27...31).contains(d) { return f.string(from: a) }
            f.dateFormat = "MMM d"
            return "\(f.string(from: a)) – \(f.string(from: b))"
        }
        f.dateFormat = "MMM d, yyyy"
        if let a = from { return "After \(f.string(from: a))" }
        return "Before \(f.string(from: to!))"
    }
}

extension String {
    var capitalizedName: String {
        contains("@") ? self : split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

// MARK: - On-device reader

/// Understands everyday descriptions instantly, with no network:
/// "the lease pdf Jordan sent in October", "invoices from last month", "unread from sam with attachments".
public enum QueryParser {
    static let stopwords: Set<String> = [
        "the", "a", "an", "that", "which", "who", "email", "emails", "mail", "message", "messages", "sent", "send",
        "me", "my", "i", "about", "with", "in", "on", "for", "of", "and", "or", "was", "is", "were", "got", "get",
        "received", "find", "show", "where", "what", "some", "any", "please", "can", "you", "it", "this", "those",
        "these", "thing", "one", "ones", "there", "had", "has", "have", "from", "to", "by", "at", "around", "regarding",
        "look", "looking", "search", "need", "want", "all", "us", "we", "our", "your", "emailed", "wrote", "write",
        "tied", "related", "relating", "linked", "connected", "concerning", "involving", "mentioning", "mentions",
        "re", "just", "like", "kind", "sort", "stuff",
    ]

    static let fileWords: [String: String] = [
        "pdf": "pdf", "pdfs": "pdf",
        "doc": "document", "docx": "document", "docs": "document", "word": "document", "document": "document", "documents": "document",
        "xls": "spreadsheet", "xlsx": "spreadsheet", "excel": "spreadsheet", "spreadsheet": "spreadsheet", "spreadsheets": "spreadsheet", "csv": "spreadsheet", "sheet": "spreadsheet",
        "ppt": "presentation", "pptx": "presentation", "powerpoint": "presentation", "keynote": "presentation", "slides": "presentation", "deck": "presentation", "presentation": "presentation",
        "image": "image", "images": "image", "photo": "image", "photos": "image", "picture": "image", "pictures": "image", "pic": "image", "pics": "image",
        "jpg": "image", "jpeg": "image", "png": "image", "heic": "image", "screenshot": "image", "screenshots": "image",
        "zip": "archive", "zips": "archive", "video": "video", "videos": "video", "mov": "video", "mp4": "video",
        "audio": "audio", "mp3": "audio", "voicemail": "audio", "recording": "audio",
    ]

    static let attachmentWords: Set<String> = ["attachment", "attachments", "attached", "file", "files"]

    static let months: [String: Int] = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4, "may": 5,
        "june": 6, "jun": 6, "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9,
        "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
    ]

    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> SearchQuery {
        var q = SearchQuery()
        q.text = text
        let rawWords = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var words = rawWords.map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "@.'-"))) }
        words = words.filter { !$0.isEmpty }
        var used = Set<Int>()
        let lower = words.map { $0.lowercased() }

        func startOfDay(_ d: Date) -> Date { calendar.startOfDay(for: d) }
        func add(_ c: Calendar.Component, _ v: Int, _ d: Date) -> Date { calendar.date(byAdding: c, value: v, to: d) ?? d }

        var i = 0
        while i < lower.count {
            let w = lower[i]
            let next = i + 1 < lower.count ? lower[i + 1] : ""
            // People: "from X", "by X", "to X", "X sent", "X's"
            if (w == "from" || w == "by") && i + 1 < lower.count && !stopwords.contains(next) && months[next] == nil && !isDateWord(next) {
                var person = lower[i + 1]
                if person.hasSuffix("'s") { person.removeLast(2) }
                q.from.append(person)
                used.formUnion([i, i + 1]); i += 2; continue
            }
            // "to X" is a person only after "sent/emailed/wrote" or for an address ("flight to denver" stays a keyword).
            let prev = i > 0 ? lower[i - 1] : ""
            if w == "to" && i + 1 < lower.count && !stopwords.contains(next) && months[next] == nil && !isDateWord(next)
                && (["sent", "emailed", "wrote", "replied", "forwarded", "i"].contains(prev) || next.contains("@")) {
                q.to.append(lower[i + 1]); used.formUnion([i, i + 1]); i += 2; continue
            }
            if (next == "sent" || next == "emailed" || next == "wrote" || next == "shared") && !stopwords.contains(w)
                && words[i].first?.isUppercase == true {
                q.from.append(w); used.insert(i); i += 1; continue
            }
            if w.hasSuffix("'s") && words[i].first?.isUppercase == true && w.count > 3 {
                q.from.append(String(w.dropLast(2))); used.insert(i); i += 1; continue
            }
            // Dates
            switch w {
            case "today":
                q.dateFrom = startOfDay(now); q.dateTo = now; used.insert(i)
            case "yesterday":
                q.dateFrom = add(.day, -1, startOfDay(now)); q.dateTo = startOfDay(now); used.insert(i)
            case "recent", "recently", "lately":
                q.dateFrom = add(.day, -30, startOfDay(now)); used.insert(i)
            case "last", "past", "this":
                if let range = relativeRange(w, next, i + 2 < lower.count ? lower[i + 2] : "", now: now, calendar: calendar) {
                    q.dateFrom = range.from; q.dateTo = range.to
                    used.formUnion(range.consumed == 3 ? [i, i + 1, i + 2] : [i, i + 1])
                    i += range.consumed; continue
                }
            case "unread", "unopened": q.unread = true; used.insert(i)
            case "starred", "flagged", "important": q.starred = (w == "important") ? nil : true; if w != "important" { used.insert(i) }
            default: break
            }
            if let m = months[w], !(w == "may" && i > 0 && ["i", "you", "we", "they"].contains(lower[i - 1])) {
                var year = calendar.component(.year, from: now)
                if let y = Int(next), (1990...2100).contains(y) { year = y; used.insert(i + 1) }
                else if m > calendar.component(.month, from: now) { year -= 1 }
                if let start = calendar.date(from: DateComponents(year: year, month: m, day: 1)) {
                    q.dateFrom = start; q.dateTo = add(.month, 1, start)
                }
                used.insert(i)
            } else if let y = Int(w), (1990...2100).contains(y), !used.contains(i) {
                if let start = calendar.date(from: DateComponents(year: y, month: 1, day: 1)) {
                    q.dateFrom = start; q.dateTo = add(.year, 1, start)
                }
                used.insert(i)
            }
            // Files
            if let kind = fileWords[w] { if !q.fileTypes.contains(kind) { q.fileTypes.append(kind) }; q.hasAttachment = true; used.insert(i) }
            if attachmentWords.contains(w) { q.hasAttachment = true; used.insert(i) }
            if ["inbox", "noise", "archive", "archived", "spam", "junk", "sent", "snoozed", "later"].contains(w) && (i > 0 && ["in", "my"].contains(lower[i - 1])) {
                q.folder = ["inbox": .inbox, "noise": .noise, "archive": .archive, "archived": .archive, "spam": .spam,
                            "junk": .spam, "sent": .sent, "snoozed": .later, "later": .later][w]
                used.insert(i)
            }
            i += 1
        }
        for (idx, w) in lower.enumerated() where !used.contains(idx) && !stopwords.contains(w) && w.count > 1 && !isDateWord(w) {
            let clean = w.replacingOccurrences(of: "'s", with: "")
            if !q.keywords.contains(clean) { q.keywords.append(clean) }
        }
        return q
    }

    static func isDateWord(_ w: String) -> Bool {
        ["today", "yesterday", "week", "month", "year", "last", "this", "past", "recent", "recently", "days", "weeks", "months", "years", "ago"].contains(w)
    }

    static func relativeRange(_ w: String, _ next: String, _ third: String, now: Date, calendar: Calendar)
        -> (from: Date, to: Date, consumed: Int)? {
        let today = calendar.startOfDay(for: now)
        func start(of c: Calendar.Component, _ d: Date) -> Date { calendar.dateInterval(of: c, for: d)?.start ?? d }
        if let n = Int(next), ["day", "days", "week", "weeks", "month", "months", "year", "years"].contains(third) {
            let comp: Calendar.Component = third.hasPrefix("day") ? .day : third.hasPrefix("week") ? .weekOfYear : third.hasPrefix("month") ? .month : .year
            return (calendar.date(byAdding: comp, value: -n, to: today) ?? today, now, 3)
        }
        let comp: Calendar.Component
        switch next {
        case "week": comp = .weekOfYear
        case "month": comp = .month
        case "year": comp = .year
        default: return nil
        }
        if w == "this" { return (start(of: comp, now), now, 2) }
        let thisStart = start(of: comp, now)
        let prevStart = calendar.date(byAdding: comp, value: -1, to: thisStart) ?? thisStart
        return (prevStart, thisStart, 2)
    }
}

// MARK: - Ranking (runs on the device)

public struct SearchResults: Sendable {
    public var messages: [MailMessage]
    public var attachments: [(message: MailMessage, attachment: AttachmentInfo)]
    /// True when nothing matched every word, so these match only some of them.
    public var isLoose = false
}

public enum SearchEngine {
    static let synonyms: [String: [String]] = [
        "invoice": ["bill", "receipt", "payment", "statement"], "receipt": ["invoice", "order", "purchase"],
        "bill": ["invoice", "statement", "receipt", "payment", "amount due"], "statement": ["invoice", "bill"],
        "payment": ["paid", "invoice", "receipt", "charge"],
        "lease": ["rental", "rent", "tenancy", "landlord"], "flight": ["boarding", "itinerary", "airline", "trip"],
        "meeting": ["call", "zoom", "invite", "calendar"], "contract": ["agreement", "signed", "docusign"],
        "resume": ["cv"], "tax": ["1099", "w-2", "irs"], "photo": ["picture", "image"], "password": ["reset", "login", "sign-in"],
    ]

    /// Strips plural and verb endings so "invoices" finds "invoice" and "renewing" finds "renewal".
    static func stem(_ w: String) -> String {
        var s = w.lowercased()
        for suffix in ["ings", "ing", "ies", "es", "ed", "s"] where s.count > suffix.count + 3 && s.hasSuffix(suffix) {
            s.removeLast(suffix.count); break
        }
        return s
    }

    static func matches(_ term: String, in haystack: String) -> Bool {
        let t = term.lowercased()
        if haystack.contains(t) { return true }
        let st = stem(t)
        return st.count >= 3 && haystack.contains(st)
    }

    static func kindMatches(_ kind: String, _ a: AttachmentInfo) -> Bool {
        let ext = a.fileExtension, mime = a.mimeType
        switch kind {
        case "pdf": return ext == "pdf" || mime == "application/pdf"
        case "image": return mime.hasPrefix("image/") || ["jpg", "jpeg", "png", "heic", "gif", "webp"].contains(ext)
        case "spreadsheet": return ["xls", "xlsx", "csv", "numbers"].contains(ext) || mime.contains("spreadsheet") || mime.contains("excel") || mime == "text/csv"
        case "document": return ["doc", "docx", "pages", "rtf", "txt", "odt"].contains(ext) || mime.contains("word")
        case "presentation": return ["ppt", "pptx", "key"].contains(ext) || mime.contains("presentation") || mime.contains("powerpoint")
        case "archive": return ["zip", "rar", "7z", "gz"].contains(ext) || mime.contains("zip")
        case "video": return mime.hasPrefix("video/") || ["mov", "mp4", "m4v"].contains(ext)
        case "audio": return mime.hasPrefix("audio/") || ["mp3", "m4a", "wav"].contains(ext)
        default: return ext == kind
        }
    }

    static func person(_ name: String, matches address: EmailAddress) -> Bool {
        let n = name.lowercased()
        let display = address.name.lowercased(), addr = address.address.lowercased()
        if display.contains(n) || addr.contains(n) { return true }
        // Allow one typo in a first name ("jordon" → "jordan").
        let first = display.split(separator: " ").first.map(String.init) ?? addr.split(separator: "@").first.map(String.init) ?? ""
        return n.count >= 4 && editDistance(n, first) <= 1
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }; if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    /// Every word the person typed has to be found (itself or a close cousin like bill → invoice),
    /// the way "bill tied to TikTok" means a bill AND TikTok. Only if nothing has them all
    /// do we fall back to emails that match some of the words, and say so.
    public static func search(_ q: SearchQuery, in all: [MailMessage], limit: Int = 200) -> SearchResults {
        let strict = search(q, in: all, limit: limit, requireAll: true)
        guard strict.messages.isEmpty, q.keywords.count > 1 else { return strict }
        var loose = search(q, in: all, limit: limit, requireAll: false)
        loose.isLoose = !loose.messages.isEmpty
        return loose
    }

    static func search(_ q: SearchQuery, in all: [MailMessage], limit: Int, requireAll: Bool) -> SearchResults {
        var scored: [(MailMessage, Double)] = []
        var files: [(MailMessage, AttachmentInfo, Double)] = []
        let related = q.related + q.keywords.flatMap { synonyms[stem($0)] ?? synonyms[$0] ?? [] }

        for m in all {
            if let f = q.folder, m.folder != f { continue }
            if q.folder == nil && (m.folder == .trash || m.folder == .spam) { continue }
            if let a = q.dateFrom, m.date < a { continue }
            if let b = q.dateTo, m.date >= b { continue }
            if q.unread == true && m.isRead { continue }
            if q.starred == true && !m.isFlagged { continue }
            if !q.from.isEmpty && !q.from.contains(where: { person($0, matches: m.from) }) { continue }
            if !q.to.isEmpty && !q.to.contains(where: { t in (m.to + m.cc).contains { person(t, matches: $0) } }) { continue }
            let atts = m.attachments ?? []
            if q.hasAttachment == true && atts.isEmpty && !m.hasAttachments { continue }
            let typed = q.fileTypes.isEmpty ? atts : atts.filter { a in q.fileTypes.contains { kindMatches($0, a) } }
            if !q.fileTypes.isEmpty && typed.isEmpty { continue }

            let subject = m.subject.lowercased()
            let sender = (m.from.name + " " + m.from.address).lowercased()
            let body = ((m.gist ?? "") + " " + m.snippet + " " + (m.searchText ?? "")).lowercased()
            let fileNames = atts.map { $0.filename.lowercased() }.joined(separator: " ")
            var score = 1.0
            var hits = 0
            var covered = 0
            let everywhere = subject + " " + fileNames + " " + sender + " " + body
            for k in q.keywords {
                var s = 0.0
                if matches(k, in: subject) { s += 4 }
                if matches(k, in: fileNames) { s += 4 }
                if matches(k, in: sender) { s += 2 }
                if matches(k, in: body) { s += 1.5 }
                if s > 0 { hits += 1; covered += 1 }
                else if (synonyms[stem(k)] ?? synonyms[k] ?? []).contains(where: { matches($0, in: everywhere) }) { covered += 1 }
                score += s
            }
            var relatedHit = false
            for r in related {
                if matches(r, in: subject) || matches(r, in: fileNames) { score += 1.5; hits += 1; relatedHit = true }
                else if matches(r, in: body) { score += 0.75; hits += 1; relatedHit = true }
            }
            if !q.keywords.isEmpty && hits == 0 { continue }
            if requireAll && !q.keywords.isEmpty {
                // A suggested related word can stand in for the word itself only when there's one word.
                let enough = covered == q.keywords.count || (q.keywords.count == 1 && relatedHit)
                if !enough { continue }
            }
            // Emails that have every word rank above ones with only some.
            score += Double(covered) * 2
            // Fresher and unread mail ranks a little higher.
            let ageDays = max(0, -m.date.timeIntervalSinceNow / 86_400)
            score += max(0, 1.5 - ageDays / 60) + (m.isRead ? 0 : 0.3)
            scored.append((m, score))

            for a in typed {
                var fs = score
                for k in q.keywords where matches(k, in: a.filename.lowercased()) { fs += 3 }
                files.append((m, a, fs))
            }
        }
        // De-duplicate the same email seen in two folders (e.g. Gmail's Inbox and All Mail).
        var seen = Set<String>()
        let ranked = scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.date > $1.0.date }
            .filter { m in m.0.messageID.isEmpty || seen.insert(m.0.messageID).inserted }
        var seenFiles = Set<String>()
        let rankedFiles = files.sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0.date > $1.0.date }
            .filter { seenFiles.insert($0.1.filename + "|" + String($0.1.size)).inserted }
        return SearchResults(messages: ranked.prefix(limit).map(\.0),
                             attachments: rankedFiles.prefix(60).map { ($0.0, $0.1) })
    }

    /// Every attachment we know about, newest first (the "All files" view).
    public static func allAttachments(in all: [MailMessage]) -> [(message: MailMessage, attachment: AttachmentInfo)] {
        all.filter { $0.folder != .trash && $0.folder != .spam }
            .sorted { $0.date > $1.date }
            .flatMap { m in (m.attachments ?? []).map { (m, $0) } }
    }
}

// MARK: - Asking the email provider (for mail older than what's on the device)

public enum ProviderSearch {
    static func imapDate(_ d: Date) -> String { IMAPParse.searchDate(d) }

    /// Gmail's own search language, which Gmail runs on its servers via X-GM-RAW.
    public static func gmailQuery(_ q: SearchQuery) -> String {
        var parts: [String] = []
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy/MM/dd"
        parts += q.from.map { "from:(\($0))" }
        parts += q.to.map { "to:(\($0))" }
        if let a = q.dateFrom { parts.append("after:\(f.string(from: a))") }
        if let b = q.dateTo { parts.append("before:\(f.string(from: b))") }
        if q.hasAttachment == true { parts.append("has:attachment") }
        for k in q.fileTypes {
            switch k {
            case "pdf": parts.append("filename:pdf")
            case "image": parts.append("(filename:jpg OR filename:png OR filename:heic OR filename:jpeg)")
            case "spreadsheet": parts.append("(filename:xlsx OR filename:xls OR filename:csv)")
            case "document": parts.append("(filename:docx OR filename:doc)")
            case "presentation": parts.append("(filename:pptx OR filename:key)")
            default: parts.append("filename:\(k)")
            }
        }
        if q.unread == true { parts.append("is:unread") }
        if q.starred == true { parts.append("is:starred") }
        for k in q.keywords {
            let alts = [k] + (SearchEngine.synonyms[SearchEngine.stem(k)] ?? []).prefix(2) + q.related.prefix(2)
            parts.append(alts.count > 1 ? "(" + alts.joined(separator: " OR ") + ")" : k)
        }
        return parts.joined(separator: " ")
    }

    /// Standard IMAP search for other providers.
    public static func imapCriteria(_ q: SearchQuery) -> String {
        var parts: [String] = []
        if let a = q.dateFrom { parts.append("SINCE \(imapDate(a))") }
        if let b = q.dateTo { parts.append("BEFORE \(imapDate(b))") }
        parts += q.from.map { "FROM \(IMAPParse.quote(ascii($0)))" }
        parts += q.to.map { "TO \(IMAPParse.quote(ascii($0)))" }
        if q.unread == true { parts.append("UNSEEN") }
        if q.starred == true { parts.append("FLAGGED") }
        parts += q.keywords.prefix(3).map { "TEXT \(IMAPParse.quote(ascii($0)))" }
        return parts.isEmpty ? "ALL" : parts.joined(separator: " ")
    }

    static func ascii(_ s: String) -> String { String(s.unicodeScalars.filter { $0.isASCII }) }
}
