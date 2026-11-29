import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Premium plans, paid through Mailbox's website (Stripe). The app never sees card details.
public enum PremiumPlan: String, Codable, Sendable, CaseIterable {
    case monthly, yearly, lifetime

    public var title: String {
        switch self {
        case .monthly: return "Monthly"
        case .yearly: return "Yearly"
        case .lifetime: return "Lifetime"
        }
    }

    public var price: String {
        switch self {
        case .monthly: return "$0.99 / month"
        case .yearly: return "$9.99 / year"
        case .lifetime: return "$19.99 once"
        }
    }

    public var hasTrial: Bool { self != .lifetime }
}

/// What the website says about a purchase.
public struct Entitlement: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable { case active, pending, none }
    public var premium: Bool
    public var plan: PremiumPlan?
    public var customer: String?
    public var state: State

    public init(premium: Bool, plan: PremiumPlan?, customer: String?, state: State) {
        self.premium = premium
        self.plan = plan
        self.customer = customer
        self.state = state
    }
}

/// Talks to /api/billing. Every failure returns nil quietly.
public struct BillingClient: Sendable {
    public static let defaultEndpoint = URL(string: "https://mailboxapp.lovable.app/api/billing")!

    public var endpoint: URL
    private let perform: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(endpoint: URL = BillingClient.defaultEndpoint,
                perform: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil) {
        self.endpoint = endpoint
        self.perform = perform ?? { request in try await URLSession.shared.data(for: request) }
    }

    func post(_ body: [String: String]) async -> [String: Any]? {
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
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

    static func entitlement(_ json: [String: Any]?) -> Entitlement? {
        guard let json, json["ok"] as? Bool == true else { return nil }
        return Entitlement(premium: json["premium"] as? Bool ?? false,
                           plan: (json["plan"] as? String).flatMap(PremiumPlan.init(rawValue:)),
                           customer: json["customer"] as? String,
                           state: (json["state"] as? String).flatMap(Entitlement.State.init(rawValue:)) ?? .none)
    }

    /// Starts a checkout. Returns the payment page to open and the session to check afterwards.
    public func checkout(_ plan: PremiumPlan, email: String?) async -> (url: URL, session: String)? {
        var body = ["task": "checkout", "plan": plan.rawValue]
        if let email, !email.isEmpty { body["email"] = email }
        guard let json = await post(body), json["ok"] as? Bool == true,
              let s = json["url"] as? String, let url = URL(string: s),
              let session = json["session"] as? String else { return nil }
        return (url, session)
    }

    public func status(session: String) async -> Entitlement? {
        Self.entitlement(await post(["task": "status", "session": session]))
    }

    public func status(customer: String) async -> Entitlement? {
        Self.entitlement(await post(["task": "status", "customer": customer]))
    }

    public func restore(email: String) async -> Entitlement? {
        Self.entitlement(await post(["task": "restore", "email": email]))
    }

    /// Stripe's page for changing or cancelling a subscription.
    public func portal(customer: String) async -> URL? {
        guard let json = await post(["task": "portal", "customer": customer]), json["ok"] as? Bool == true,
              let s = json["url"] as? String else { return nil }
        return URL(string: s)
    }
}
