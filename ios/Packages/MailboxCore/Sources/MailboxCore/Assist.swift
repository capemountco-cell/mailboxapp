import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Talks to Mailbox's web service for smarter sorting, one-line gists and quick replies.
/// Every failure returns nil quietly so the app keeps working with on-device results.
public struct AssistClient: Sendable {
    public static let defaultEndpoint = URL(string: "https://mailboxapp.lovable.app/api/assist")!

    public struct Result: Codable, Sendable, Equatable {
        public var id: String
        public var category: MailCategory
        public var spam: Bool
        public var gist: String
    }

    struct TriageItem: Codable {
        var id: String
        var from: String
        var subject: String
        var snippet: String
        var localSpamScore: Double
    }

    public var endpoint: URL
    public var timeout: TimeInterval
    private let perform: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(endpoint: URL = AssistClient.defaultEndpoint, timeout: TimeInterval = 12,
                perform: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil) {
        self.endpoint = endpoint
        self.timeout = timeout
        self.perform = perform ?? { request in try await URLSession.shared.data(for: request) }
    }

    static func item(_ m: MailMessage) -> TriageItem {
        TriageItem(id: m.id, from: m.from.name.isEmpty ? m.from.address : "\(m.from.name) <\(m.from.address)>",
                   subject: m.subject, snippet: String(m.snippet.prefix(600)), localSpamScore: m.spamScore)
    }

    private func post(_ body: [String: Any]) async -> [String: Any]? {
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Mailbox-Client")
        do {
            let (responseData, response) = try await perform(request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return try JSONSerialization.jsonObject(with: responseData) as? [String: Any]
        } catch {
            return nil
        }
    }

    public func triage(_ messages: [MailMessage]) async -> [Result]? {
        guard !messages.isEmpty else { return [] }
        let items = messages.prefix(25).map { m -> [String: Any] in
            let i = Self.item(m)
            return ["id": i.id, "from": i.from, "subject": i.subject, "snippet": i.snippet, "localSpamScore": i.localSpamScore]
        }
        guard let json = await post(["task": "triage", "items": items]),
              let raw = json["results"],
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let results = try? JSONDecoder().decode([Result].self, from: data) else { return nil }
        return results
    }

    public func replies(for message: MailMessage, body: String) async -> [String]? {
        let item: [String: Any] = ["id": message.id,
                                   "from": message.from.address,
                                   "subject": message.subject,
                                   "snippet": String(body.prefix(1200))]
        guard let json = await post(["task": "replies", "item": item]),
              let replies = json["replies"] as? [String], !replies.isEmpty else { return nil }
        return replies
    }

    /// Turns a plain-English search into structured filters. Only the typed words are sent, never email.
    public func understand(search text: String, now: Date = Date(), timeZone: TimeZone = .current) async -> SearchQuery? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd EEEE"
        guard let json = await post(["task": "search", "query": String(text.prefix(300)), "today": f.string(from: now)]),
              let s = json["search"] as? [String: Any] else { return nil }
        return SearchQuery.fromServer(s, text: text, timeZone: timeZone)
    }

    /// Applies server results. Your own sender rules always win; the server can't demote an alert,
    /// can only move clean mail to Spam when the device was already unsure, and can rescue a missed alert from Noise.
    /// `rules`: the user's own email rules. A message one of them places (or marks important) keeps its
    /// place: the server can add a summary but never move it.
    public static func apply(_ results: [Result], to messages: inout [MailMessage], lists: SenderLists = SenderLists(),
                             rules: [MailRule] = []) {
        let active = rules.filter(\.enabled)
        let byID = Dictionary(results.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for i in messages.indices {
            guard let r = byID[messages[i].id] else { continue }
            let gist = r.gist.trimmingCharacters(in: .whitespacesAndNewlines)
            if !gist.isEmpty { messages[i].gist = gist }
            let from = messages[i].from
            if lists.rule(for: from.address) != nil || lists.isNoiseSender(from) { continue }
            if let o = RuleEngine.evaluate(active, for: messages[i]), o.place != .keep || o.important { continue }
            let trusted = lists.isInboxSender(from)
            switch messages[i].folder {
            case .inbox:
                if messages[i].category == .alert { continue }
                if r.spam && messages[i].spamScore >= SpamFilter.uncertainLow && !trusted {
                    messages[i].folder = .spam
                    messages[i].category = .spam
                    if messages[i].spamReasons.isEmpty {
                        messages[i].spamReasons = ["It looks like unsolicited or deceptive mail."]
                    }
                } else if !r.category.belongsInInbox && r.category != .spam && !trusted {
                    messages[i].category = r.category
                    messages[i].folder = .noise
                    messages[i].newSender = nil
                } else if r.category.belongsInInbox {
                    messages[i].category = r.category
                }
            case .noise:
                if r.category == .alert {
                    messages[i].category = .alert
                    messages[i].folder = .inbox
                }
            default:
                break
            }
        }
    }
}
