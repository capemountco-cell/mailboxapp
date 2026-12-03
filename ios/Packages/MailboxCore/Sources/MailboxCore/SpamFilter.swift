import Foundation

/// Everything the filter looks at for one message.
public struct SpamInput: Sendable {
    public var from: EmailAddress
    public var replyTo: EmailAddress?
    public var subject: String
    public var body: String
    public var headers: MailHeaders

    public init(from: EmailAddress, replyTo: EmailAddress? = nil, subject: String, body: String, headers: MailHeaders = MailHeaders()) {
        self.from = from
        self.replyTo = replyTo
        self.subject = subject
        self.body = body
        self.headers = headers
    }
}

public struct SpamVerdict: Sendable, Equatable {
    /// 0 = clean, 1 = certainly spam.
    public var score: Double
    public var reasons: [String]

    public var isSpam: Bool { score >= SpamFilter.spamThreshold }
    /// Not sure either way — worth a second opinion from the server.
    public var isUncertain: Bool { score >= SpamFilter.uncertainLow && score < SpamFilter.spamThreshold }
}

/// Word counts learned from the user's own "Spam" / "Not spam" taps.
public struct SpamModel: Codable, Sendable, Equatable {
    public var spamCounts: [String: Int] = [:]
    public var hamCounts: [String: Int] = [:]
    public var spamDocs: Int = 0
    public var hamDocs: Int = 0

    public init() {}

    public mutating func learn(tokens: Set<String>, isSpam: Bool, weight: Int = 1) {
        for t in tokens {
            if isSpam { spamCounts[t, default: 0] += weight } else { hamCounts[t, default: 0] += weight }
        }
        if isSpam { spamDocs += weight } else { hamDocs += weight }
    }

    /// Reverses an earlier lesson (when the user changes their mind).
    public mutating func unlearn(tokens: Set<String>, isSpam: Bool) {
        for t in tokens {
            if isSpam { spamCounts[t] = max(0, (spamCounts[t] ?? 0) - 1) } else { hamCounts[t] = max(0, (hamCounts[t] ?? 0) - 1) }
        }
        if isSpam { spamDocs = max(0, spamDocs - 1) } else { hamDocs = max(0, hamDocs - 1) }
    }
}

/// Senders the user has explicitly allowed or blocked, plus people they write to.
public struct SenderLists: Codable, Sendable, Equatable {
    public var allowedSenders: Set<String> = []
    public var blockedSenders: Set<String> = []
    public var allowedDomains: Set<String> = []
    public var blockedDomains: Set<String> = []
    /// Addresses the user has sent mail to — trusted automatically.
    public var contacts: Set<String> = []
    /// Senders the user wants kept out of the Inbox (but not treated as spam).
    public var noiseSenders: Set<String> = []
    public var noiseDomains: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey {
        case allowedSenders, blockedSenders, allowedDomains, blockedDomains, contacts, noiseSenders, noiseDomains
    }

    /// Tolerates fields missing from older saved data.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowedSenders = try c.decodeIfPresent(Set<String>.self, forKey: .allowedSenders) ?? []
        blockedSenders = try c.decodeIfPresent(Set<String>.self, forKey: .blockedSenders) ?? []
        allowedDomains = try c.decodeIfPresent(Set<String>.self, forKey: .allowedDomains) ?? []
        blockedDomains = try c.decodeIfPresent(Set<String>.self, forKey: .blockedDomains) ?? []
        contacts = try c.decodeIfPresent(Set<String>.self, forKey: .contacts) ?? []
        noiseSenders = try c.decodeIfPresent(Set<String>.self, forKey: .noiseSenders) ?? []
        noiseDomains = try c.decodeIfPresent(Set<String>.self, forKey: .noiseDomains) ?? []
    }

    /// The user explicitly wants this sender in the Inbox (or writes to them).
    public func isInboxSender(_ a: EmailAddress) -> Bool {
        let addr = a.address.lowercased()
        return allowedSenders.contains(addr) || allowedDomains.contains(a.domain) || contacts.contains(addr)
    }

    public func isNoiseSender(_ a: EmailAddress) -> Bool {
        noiseSenders.contains(a.address.lowercased()) || noiseDomains.contains(a.domain)
    }

    public enum Rule: String, Sendable { case inbox, noise, block }

    /// Sets the one rule for a sender, clearing any other. Rules always win over automatic sorting.
    public mutating func set(_ rule: Rule, for address: String) {
        let a = address.lowercased()
        allowedSenders.remove(a); noiseSenders.remove(a); blockedSenders.remove(a)
        switch rule {
        case .inbox: allowedSenders.insert(a)
        case .noise: noiseSenders.insert(a)
        case .block: blockedSenders.insert(a)
        }
    }

    public func rule(for address: String) -> Rule? {
        let a = address.lowercased()
        if blockedSenders.contains(a) { return .block }
        if allowedSenders.contains(a) { return .inbox }
        if noiseSenders.contains(a) { return .noise }
        return nil
    }

    public func isAllowed(_ a: EmailAddress) -> Bool {
        let addr = a.address.lowercased()
        return allowedSenders.contains(addr) || allowedDomains.contains(a.domain) || contacts.contains(addr)
    }

    public func isBlocked(_ a: EmailAddress) -> Bool {
        blockedSenders.contains(a.address.lowercased()) || blockedDomains.contains(a.domain)
    }
}

public struct SpamFilter: Sendable {
    public static let spamThreshold = 0.8
    public static let uncertainLow = 0.45
    /// How sure the filter must be to send mail the provider delivered to the Inbox to Spam instead.
    public static let overruleInboxThreshold = 0.97

    public var model: SpamModel
    public var lists: SenderLists

    public init(model: SpamModel = SpamModel(), lists: SenderLists = SenderLists()) {
        self.model = model
        self.lists = lists
    }

    // MARK: Tokens

    public static func tokens(subject: String, body: String, from: EmailAddress) -> Set<String> {
        var out = Set<String>()
        func words(_ s: String) -> [String] {
            s.lowercased()
                .split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "$" || $0 == "'") })
                .map(String.init)
                .filter { $0.count >= 3 && $0.count <= 24 }
        }
        for w in words(subject) { out.insert("s:" + w) }
        for w in words(String(body.prefix(4000))) { out.insert(w) }
        if !from.domain.isEmpty { out.insert("d:" + from.domain) }
        return out
    }

    // MARK: Bayes

    /// Log-odds from the learned + built-in word counts, using only the most telling words.
    func bayesLogit(_ tokens: Set<String>) -> Double {
        let seed = SeedCorpus.model
        let spamDocs = Double(model.spamDocs + seed.spamDocs)
        let hamDocs = Double(model.hamDocs + seed.hamDocs)
        guard spamDocs > 0, hamDocs > 0 else { return 0 }
        var evidence: [Double] = []
        for t in tokens {
            let s = Double((model.spamCounts[t] ?? 0) * 3 + (seed.spamCounts[t] ?? 0))
            let h = Double((model.hamCounts[t] ?? 0) * 3 + (seed.hamCounts[t] ?? 0))
            guard s + h >= 1 else { continue }
            let ps = (s + 0.5) / (spamDocs + 1)
            let ph = (h + 0.5) / (hamDocs + 1)
            evidence.append(log(ps / ph))
        }
        let strongest = evidence.sorted { abs($0) > abs($1) }.prefix(15)
        let sum = strongest.reduce(0, +)
        return max(-8, min(8, sum))
    }

    // MARK: Rules

    /// Brand → the root names of domains that legitimately send for it.
    static let brands: [String: [String]] = [
        "paypal": ["paypal"], "apple": ["apple", "icloud", "me"], "icloud": ["apple", "icloud"],
        "amazon": ["amazon", "amazonses"], "netflix": ["netflix"], "microsoft": ["microsoft", "outlook", "office", "live"],
        "outlook": ["microsoft", "outlook", "live"], "office365": ["microsoft", "office"],
        "wells fargo": ["wellsfargo"], "chase": ["chase", "jpmorgan"], "bank of america": ["bankofamerica", "bofa"],
        "citibank": ["citi", "citibank"], "irs": ["irs"], "fedex": ["fedex"], "ups": ["ups"], "dhl": ["dhl"],
        "usps": ["usps"], "coinbase": ["coinbase"], "binance": ["binance"], "google": ["google", "youtube", "gmail"],
        "facebook": ["facebook", "facebookmail", "meta"], "instagram": ["instagram", "facebookmail", "meta"],
        "docusign": ["docusign"], "geek squad": ["bestbuy", "geeksquad"], "norton": ["norton", "nortonlifelock", "gen"],
        "mcafee": ["mcafee"], "venmo": ["venmo", "paypal"], "cash app": ["cash", "square", "squareup"], "zelle": ["zellepay", "zelle"],
    ]

    /// Root label of a domain: "mail.apple.com" → "apple", "x.co.uk" → "x".
    static func rootLabel(_ domain: String) -> String {
        var labels = domain.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return domain }
        labels.removeLast()
        if let last = labels.last, ["co", "com", "org", "net", "gov", "ac"].contains(last), labels.count >= 2 { labels.removeLast() }
        return labels.last ?? domain
    }

    static func impersonatedBrand(name: String, domain: String) -> String? {
        guard !name.isEmpty, !domain.isEmpty else { return nil }
        let root = rootLabel(domain)
        for (brand, roots) in brands.sorted(by: { $0.key < $1.key }) {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: brand) + "\\b"
            guard name.range(of: pattern, options: .regularExpression) != nil else { continue }
            if !roots.contains(root) { return brand }
        }
        return nil
    }

    static let scamPhrases = ["verify your account", "account suspended", "account has been suspended", "confirm your identity",
                              "unusual sign-in", "unusual activity", "click here", "act now", "limited time", "you have won",
                              "you've won", "winner", "congratulations", "claim your", "gift card", "wire transfer",
                              "bitcoin", "crypto", "investment opportunity", "guaranteed", "100% free", "risk-free",
                              "no credit check", "lowest price", "earn money", "work from home", "make money fast",
                              "dear customer", "dear user", "dear friend", "inheritance", "beneficiary", "lottery",
                              "prince", "urgent response", "final notice", "payment failed", "update your payment",
                              "your package could not be delivered", "delivery attempt failed", "refund pending",
                              "password expires", "mailbox is full", "storage is full", "viagra", "cialis", "casino",
                              "hot singles", "weight loss", "miracle", "extended warranty", "car warranty", "pre-approved",
                              "unsubscribe here to stop", "this is not spam", "reply with your", "kindly", "100% guaranteed"]

    static let shorteners = ["bit.ly", "tinyurl.com", "t.co/", "goo.gl", "ow.ly", "is.gd", "buff.ly", "cutt.ly", "rb.gy", "shorturl.at"]

    public func evaluate(_ input: SpamInput) -> SpamVerdict {
        if lists.isBlocked(input.from) {
            return SpamVerdict(score: 0.99, reasons: ["You blocked this sender."])
        }
        if lists.isAllowed(input.from) {
            return SpamVerdict(score: 0.01, reasons: [])
        }

        var logit = bayesLogit(Self.tokens(subject: input.subject, body: input.body, from: input.from)) * 0.6 - 1.0
        var reasons: [String] = []
        let h = input.headers
        // Only your own provider's verdict counts (the topmost one): older ones come from forwarding
        // addresses, mailing lists or the sender, and "fail" there for perfectly good mail.
        let ownAuth = Categorizer.ownAuthResults(h)
        let spf = (ownAuth.isEmpty ? (h["received-spf"] ?? "").lowercased() : "")
        let auth = ownAuth + " " + spf
        let dkimPass = auth.contains("dkim=pass")
        let dmarcPass = auth.contains("dmarc=pass")

        if auth.contains("dmarc=fail") { logit += 2.5; reasons.append("The sender’s domain says it didn’t send this (DMARC failed).") }
        if auth.contains("dkim=fail") && !dkimPass { logit += 1.2; reasons.append("The message signature didn’t check out.") }
        // Forwarding breaks SPF; it only matters when nothing else vouches for the sender.
        if !dkimPass && !dmarcPass {
            if auth.contains("spf=fail") || spf.hasPrefix("fail") { logit += 1.2; reasons.append("It came from a server not allowed to send for this domain.") }
            else if auth.contains("spf=softfail") || spf.hasPrefix("softfail") { logit += 0.5 }
        }
        if dkimPass && dmarcPass { logit -= 1.0 }

        let spamFlag = (h["x-spam-flag"] ?? "").lowercased()
        let spamStatus = (h["x-spam-status"] ?? "").lowercased()
        if spamFlag.hasPrefix("yes") || spamStatus.hasPrefix("yes") {
            logit += 2.5; reasons.append("Your mail provider also marked it as spam.")
        }

        // Display name pretending to be a brand the domain doesn't belong to.
        let name = input.from.name.lowercased()
        let domain = input.from.domain
        if let brand = Self.impersonatedBrand(name: name, domain: domain) {
            logit += 3.0
            reasons.append("It says it’s from \(brand.capitalized) but was sent from \(domain).")
        }
        // Display name contains a different email address.
        if let embedded = AddressParser.parse(input.from.name), embedded.address.contains("@"),
           embedded.domain != domain, !embedded.domain.isEmpty {
            logit += 2.5; reasons.append("The sender name shows a different address than the real one.")
        }
        if let reply = input.replyTo, !reply.domain.isEmpty, reply.domain != domain,
           h["list-unsubscribe"] == nil {
            logit += 0.8; reasons.append("Replies would go to a different address (\(reply.domain)).")
        }

        let subject = input.subject
        let letters = subject.filter(\.isLetter)
        if letters.count > 10, Double(letters.filter(\.isUppercase).count) / Double(letters.count) > 0.7 {
            logit += 1.0; reasons.append("The subject is shouting in capitals.")
        }
        if subject.contains("!!") || subject.contains("$$") { logit += 0.6 }

        let text = (subject + " " + input.body.prefix(6000)).lowercased()
        let hits = Self.scamPhrases.filter { text.contains($0) }
        if !hits.isEmpty {
            logit += min(3.0, Double(hits.count) * 0.6)
            reasons.append("It uses wording common in scams (“\(hits.prefix(2).joined(separator: "”, “"))”).")
        }
        if text.range(of: "https?://\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}", options: .regularExpression) != nil {
            logit += 2.0; reasons.append("A link points straight at a numeric server address.")
        }
        if Self.shorteners.contains(where: { text.contains($0) }) {
            logit += 0.8; reasons.append("It hides links behind a link shortener.")
        }
        if h["list-unsubscribe"] != nil && auth.contains("dkim=pass") { logit -= 1.0 }
        // Sign-in and verification codes look "spammy" to word counts but are wanted mail.
        let opening = String(input.body.prefix(400))
        if Categorizer.isLoginCode(subject: input.subject, snippet: opening)
            || Categorizer.isAccountAccess(subject: input.subject, snippet: opening),
           !auth.contains("dmarc=fail"), !(auth.contains("dkim=fail") && !dkimPass) { logit -= 2.5 }

        let score = 1 / (1 + exp(-logit))
        return SpamVerdict(score: score, reasons: score >= Self.uncertainLow ? reasons : [])
    }

    public mutating func learn(_ message: MailMessage, isSpam: Bool) {
        let t = Self.tokens(subject: message.subject, body: message.snippet, from: message.from)
        model.learn(tokens: t, isSpam: isSpam)
        lists.set(isSpam ? .block : .inbox, for: message.from.address)
    }
}

/// A small built-in starter set so the filter is useful on day one.
enum SeedCorpus {
    static let spam = [
        "URGENT: verify your account now or it will be suspended click here",
        "Congratulations you have won a $1000 gift card claim your prize today",
        "Dear customer your package could not be delivered update your payment details",
        "Make money fast from home guaranteed income no experience needed",
        "Limited time offer act now lowest price on meds viagra cialis",
        "Your mailbox is full verify your password to keep receiving email",
        "Investment opportunity bitcoin crypto double your money guaranteed returns",
        "I am a prince and need your help with a wire transfer of inheritance funds kindly reply",
        "Final notice your car warranty is about to expire call now",
        "Hot singles in your area are waiting click here",
        "You are pre-approved for a loan no credit check required apply now",
        "Unusual sign-in activity detected confirm your identity immediately",
        "Your account has been suspended due to unusual activity login to restore access",
        "Claim your refund pending from the IRS submit your bank details",
        "Lose weight fast with this miracle pill 100% guaranteed risk-free",
        "Exclusive casino bonus free spins deposit now and win big",
        "Dear friend I have a business proposal for you beneficiary of a large sum",
        "Payment failed update your payment information to avoid service interruption",
        "Earn $5000 a week working from home click the link below",
        "Your Netflix membership is on hold update billing details now",
    ]
    static let ham = [
        "Hi, are we still on for lunch tomorrow? Let me know what time works",
        "Here are the notes from today's meeting and the next steps for the project",
        "Your order has shipped and will arrive on Thursday track your package",
        "Thanks for your help yesterday, really appreciated it",
        "Can you review the attached document before Friday's deadline",
        "Weekly newsletter: the best stories this week in design and technology",
        "Reminder: your dentist appointment is scheduled for Monday at 10am",
        "Your receipt from the coffee shop thank you for your purchase",
        "Mom says hi, the family dinner is at six on Sunday",
        "The quarterly report is ready for your review, see the summary below",
        "Flight confirmation your trip to Denver booking reference and itinerary",
        "Happy birthday! Hope you have a wonderful day",
        "Invoice for last month's work is attached, payment due in 30 days",
        "Pull request merged into main, deployment finished successfully",
        "Your statement is available to view online in your account",
        "Can we move our call to 3pm? Something came up this morning",
        "Photos from the weekend trip are in the shared album",
        "Welcome to the team! Here is everything you need for your first week",
        "Your library book is due back next week",
        "Thanks for subscribing, here's what to expect from our monthly updates",
    ]

    static let model: SpamModel = {
        var m = SpamModel()
        let none = EmailAddress(address: "")
        for s in spam { m.learn(tokens: SpamFilter.tokens(subject: "", body: s, from: none), isSpam: true) }
        for s in ham { m.learn(tokens: SpamFilter.tokens(subject: "", body: s, from: none), isSpam: false) }
        return m
    }()
}
