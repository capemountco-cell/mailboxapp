import Foundation

/// One order on its way, built only from the emails the shop and carrier send (on the device,
/// no tracking service): who it's from, how far along it is, when it arrives, and the tracking number.
public struct Shipment: Identifiable, Hashable, Sendable {
    public enum Stage: Int, Comparable, Sendable, CaseIterable {
        case ordered = 0, shipped, outForDelivery, delivered
        public static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
        public var title: String {
            switch self {
            case .ordered: return "Ordered"
            case .shipped: return "Shipped"
            case .outForDelivery: return "Out for delivery"
            case .delivered: return "Delivered"
            }
        }
    }

    public var id: String
    /// The shop (or carrier, when the shop never wrote).
    public var store: String
    public var stage: Stage
    /// "Thursday", "today", "Dec 12" — as the email put it.
    public var arrives: String?
    public var carrier: Carrier?
    public var trackingNumber: String?
    /// When the latest email about it arrived.
    public var updated: Date
    /// The newest email about it, to open from the card.
    public var latestMessageID: String

    /// "Arrives today", "Arrives Thursday", "Out for delivery", "Delivered 2:14 PM", "Ordered Sunday".
    public func statusLine(now: Date = Date(), calendar: Calendar = .current) -> String {
        switch stage {
        case .delivered:
            let time = updated.formatted(date: .omitted, time: .shortened)
            return calendar.isDate(updated, inSameDayAs: now) ? "Delivered \(time)" : "Delivered " + updated.formatted(.dateTime.weekday(.wide))
        case .outForDelivery:
            return "Arrives today"
        case .shipped:
            if let arrives { return "Arrives \(arrives)" }
            return "Shipped"
        case .ordered:
            if let arrives { return "Arrives \(arrives)" }
            let day = calendar.isDate(updated, inSameDayAs: now) ? "today" : updated.formatted(.dateTime.weekday(.wide))
            return "Ordered \(day)"
        }
    }
}

public enum Carrier: String, Sendable, Hashable {
    case ups = "UPS", fedex = "FedEx", usps = "USPS", dhl = "DHL", amazon = "Amazon"

    /// The carrier's own tracking page with the number filled in (no account or service needed).
    public func trackingURL(_ number: String) -> URL? {
        let n = number.replacingOccurrences(of: " ", with: "")
        switch self {
        case .ups: return URL(string: "https://www.ups.com/track?tracknum=\(n)")
        case .fedex: return URL(string: "https://www.fedex.com/fedextrack/?trknbr=\(n)")
        case .usps: return URL(string: "https://tools.usps.com/go/TrackConfirmAction?tLabels=\(n)")
        case .dhl: return URL(string: "https://www.dhl.com/global-en/home/tracking.html?tracking-id=\(n)")
        case .amazon: return URL(string: "https://www.amazon.com/progress-tracker/package?trackingId=\(n)")
        }
    }
}

public enum PackageTracker {
    /// Delivered packages stay on the card this long, then drop off.
    public static let deliveredKeep: TimeInterval = 2 * 86_400
    /// Only recent emails count; an order nobody wrote about for three weeks is done.
    public static let lookBack: TimeInterval = 21 * 86_400

    /// The packages worth showing now, the ones arriving soonest first.
    public static func shipments(in messages: [MailMessage], now: Date = Date()) -> [Shipment] {
        let recent = messages.filter {
            $0.folder != .spam && $0.folder != .trash && $0.folder != .sent && now.timeIntervalSince($0.date) < lookBack
        }
        var byKey: [String: Shipment] = [:]
        var keyForTracking: [String: String] = [:]
        for m in recent.sorted(by: { $0.date < $1.date }) {
            let text = m.subject + "\n" + m.snippet + "\n" + String((m.searchText ?? "").prefix(4000))
            guard let stage = stage(in: text, subject: m.subject) else { continue }
            let tracking = trackingNumber(in: text)
            let fromCarrier = carrier(forSender: m.from.address)
            let carrierGuess = tracking.flatMap { carrier(forNumber: $0) } ?? fromCarrier
            let order = orderNumber(in: text)
            let domain = baseDomain(m.from.address)
            // Same tracking number = same parcel, whoever wrote; otherwise the shop's order number; otherwise the shop.
            let orderKey = order.map { "o:\(domain):\($0)" }
            var key = tracking.map { "t:" + $0 } ?? orderKey ?? "s:\(domain)"
            if let orderKey, byKey[orderKey] != nil { key = orderKey }
            if let tracking, let existing = keyForTracking[tracking] { key = existing }
            if tracking == nil, key.hasPrefix("s:"), let open = byKey.first(where: { $0.key.hasPrefix("o:\(domain):") && $0.value.stage < .delivered })?.key {
                key = open
            }
            let arrives = arrivalDay(in: text)
            let store = fromCarrier == nil ? m.from.displayName : nil
            if var s = byKey[key] {
                if stage >= s.stage { s.stage = stage }
                if let arrives, stage < .delivered { s.arrives = arrives }
                if s.trackingNumber == nil, let tracking { s.trackingNumber = tracking }
                if s.carrier == nil { s.carrier = carrierGuess }
                if let store, fromCarrier == nil, s.store == s.carrier?.rawValue { s.store = store }
                s.updated = m.date
                s.latestMessageID = m.id
                byKey[key] = s
            } else {
                byKey[key] = Shipment(id: key, store: store ?? (carrierGuess?.rawValue ?? m.from.displayName),
                                      stage: stage, arrives: stage < .delivered ? arrives : nil,
                                      carrier: carrierGuess, trackingNumber: tracking,
                                      updated: m.date, latestMessageID: m.id)
            }
            if let tracking { keyForTracking[tracking] = key }
        }
        return byKey.values
            .filter { $0.stage != .delivered || now.timeIntervalSince($0.updated) < deliveredKeep }
            .sorted { a, b in
                // Out for delivery first, then shipped, then ordered; delivered at the bottom.
                func rank(_ s: Shipment) -> Int { s.stage == .delivered ? -1 : s.stage.rawValue }
                return rank(a) != rank(b) ? rank(a) > rank(b) : a.updated > b.updated
            }
    }

    // MARK: Reading the emails

    public static func stage(in text: String, subject: String) -> Shipment.Stage? {
        let t = text.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        // Not parcels: "delivered" in a newsletter, a failed-delivery scam is already in Spam.
        if has(["has been delivered", "was delivered", "your package was delivered", "your order was delivered",
                "your order has been delivered", "your package has been delivered", "delivered:", "parcel delivered", "left at front door"]) {
            return .delivered
        }
        if has(["out for delivery", "arriving today", "will be delivered today", "on the truck"]) { return .outForDelivery }
        if has(["has shipped", "have shipped", "was shipped", "has been shipped", "is on its way", "shipped:",
                "your package is coming", "in transit", "tracking number", "track your package", "track package"]) {
            return .shipped
        }
        let s = subject.lowercased()
        if s.contains("order confirmation") || s.contains("order confirmed") || s.contains("thanks for your order")
            || s.contains("thank you for your order") || s.contains("we received your order") || s.contains("your order #") {
            return .ordered
        }
        return nil
    }

    /// UPS (1Z…), FedEx (12/15 digits next to "tracking"), USPS (20–22 digits starting 9), Amazon (TBA…), DHL (10 digits after "DHL").
    static func trackingNumber(in text: String) -> String? {
        if let ups = first(#"\b(1Z[0-9A-Z]{16})\b"#, in: text.uppercased()) { return ups }
        if let tba = first(#"\b(TBA\d{9,12})\b"#, in: text.uppercased()) { return tba }
        if let usps = first(#"\b(9[1-5]\d{18,20})\b"#, in: text.replacingOccurrences(of: " ", with: "")) { return usps }
        if let near = first(#"(?i)\b(?:tracking|track(?:ing)? (?:no|number|#)|waybill)\b[^0-9A-Z\n]{0,20}([0-9]{10,15})\b"#, in: text) { return near }
        return nil
    }

    static func carrier(forNumber n: String) -> Carrier? {
        if n.hasPrefix("1Z") { return .ups }
        if n.hasPrefix("TBA") { return .amazon }
        if n.hasPrefix("9"), n.count >= 20 { return .usps }
        if n.count == 12 || n.count == 15 { return .fedex }
        if n.count == 10 { return .dhl }
        return nil
    }

    static func carrier(forSender address: String) -> Carrier? {
        let d = baseDomain(address)
        switch d {
        case "ups.com": return .ups
        case "fedex.com": return .fedex
        case "usps.com": return .usps
        case "dhl.com": return .dhl
        default: return nil
        }
    }

    static func orderNumber(in text: String) -> String? {
        first(#"(?i)\border\s*(?:number|no\.?|#)?\s*[:#]?\s*#?([A-Z0-9][A-Z0-9-]{4,20}\d)\b"#, in: text)
    }

    static func arrivalDay(in text: String) -> String? {
        guard let fact = KeyFacts.delivery(in: text), fact.hasPrefix("Arrives ") else { return nil }
        return String(fact.dropFirst("Arrives ".count))
    }

    static func baseDomain(_ address: String) -> String {
        let host = address.split(separator: "@").last.map { $0.lowercased() } ?? ""
        let parts = host.split(separator: ".")
        return parts.count >= 2 ? parts.suffix(2).joined(separator: ".") : host
    }

    private static func first(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1,
              m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}

extension MailMessage {
    /// Sent from an address that doesn't take replies (noreply@, donotreply@, no-reply@…), with no other
    /// Reply-To to write back to. Such emails are notices, not conversations.
    public var isNoReply: Bool {
        func noReply(_ address: String) -> Bool {
            let local = address.split(separator: "@").first.map { $0.lowercased() } ?? ""
            let flat = local.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
                .replacingOccurrences(of: ".", with: "")
            return flat.hasPrefix("noreply") || flat.hasPrefix("donotreply") || flat.hasPrefix("dontreply")
                || flat.hasSuffix("noreply") || flat.hasSuffix("donotreply")
        }
        if let replyTo, !replyTo.address.isEmpty, replyTo.address.lowercased() != from.address.lowercased() {
            return noReply(replyTo.address)
        }
        return noReply(from.address)
    }
}
