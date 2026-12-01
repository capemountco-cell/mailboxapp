import SwiftUI
import MailboxCore

/// Settings › Appearance › "Show packages in Inbox" (on by default).
enum PackagesSetting {
    static let key = "showPackages"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// Settings › Appearance › "Open no-reply emails as a card" (on by default): emails from noreply@-style
/// addresses open as a light card you swipe away, with no Reply box, since nobody reads replies to them.
enum NoReplyCards {
    static let key = "noReplyCards"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// The quiet line at the top of a no-reply email.
struct NoReplyNote: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left").font(.system(size: 12, weight: .semibold))
                .overlay(Rectangle().frame(width: 18, height: 1.6).rotationEffect(.degrees(-35)))
            Text("No-reply sender · replies to this address aren’t read")
                .font(.system(size: 12.5, weight: .medium))
        }
        .foregroundStyle(Palette.ink2)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(Palette.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("No-reply sender. Replies to this address aren't read.")
    }
}

/// Settings › Appearance › "Show labels in the email list" (on by default): Package, Bill due, Sign, Paid.
enum RowLabels {
    static let key = "showRowLabels"
}

extension Shipment {
    /// The card's one-line summary when folded: "Sole Supply out for delivery · 2 more on the way".
    static func foldedLine(_ list: [Shipment], now: Date = Date()) -> String {
        guard let top = list.first else { return "" }
        let lead: String
        switch top.stage {
        case .outForDelivery: lead = "\(top.store) out for delivery"
        case .delivered: lead = "\(top.store) \(top.statusLine(now: now).lowercased())"
        default: lead = "\(top.store) · \(top.statusLine(now: now).lowercased())"
        }
        let more = list.dropFirst().filter { $0.stage != .delivered }.count
        return more == 0 ? lead : "\(lead) · \(more) more on the way"
    }
}

/// Packages at the top of the Inbox, read from shipping emails on the device: folded to one line,
/// one tap opens each order's progress, tracking number (Copy) and the carrier's own tracking page.
/// Only shows while something is on its way or was delivered in the last two days.
struct PackagesCard: View {
    let shipments: [Shipment]
    @AppStorage("packagesExpanded") private var expanded = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.25)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    icon
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Packages").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                        if !expanded {
                            Text(Shipment.foldedLine(shipments))
                                .font(.system(size: 13)).foregroundStyle(Palette.ink2).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink2)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Packages, open" : "Packages: \(Shipment.foldedLine(shipments))")
            .accessibilityHint(expanded ? "Folds the list" : "Shows each package")

            if expanded {
                ForEach(shipments) { s in
                    Divider().overlay(Palette.hairline)
                    PackageRow(shipment: s, openURL: { openURL($0) })
                }
            }
        }
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(hex: 0xDCE2E1)))
    }

    private var icon: some View {
        let delivered = shipments.first?.stage == .delivered
        let tone: Tone = delivered ? .good : .info
        return Image(systemName: delivered ? "checkmark" : "shippingbox")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(tone.ink)
            .frame(width: 30, height: 30)
            .background(tone.fill(), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct PackageRow: View {
    let shipment: Shipment
    let openURL: (URL) -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Button {
                    NotificationCenter.default.post(name: .mailboxOpenMessage, object: shipment.latestMessageID)
                } label: {
                    Text(shipment.store).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Open the latest email about it")
                Spacer(minLength: 8)
                Text(shipment.statusLine())
                    .font(.system(size: 13, weight: shipment.stage >= .outForDelivery ? .semibold : .regular))
                    .foregroundStyle(shipment.stage == .delivered ? Tone.good.ink : (shipment.stage == .outForDelivery ? Tone.info.ink : Palette.ink2))
            }
            progress
            if let number = shipment.trackingNumber {
                HStack(spacing: 8) {
                    Text([shipment.carrier?.rawValue, number].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Palette.ink2)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 6)
                    Button {
                        Clipboard.copy(number)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 10).frame(minHeight: 32)
                            .background(Palette.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let carrier = shipment.carrier, let url = carrier.trackingURL(number), shipment.stage != .delivered {
                        Button { openURL(url) } label: {
                            Text("Track on \(carrier.rawValue) ↗")
                                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 10).frame(minHeight: 32)
                                .background(Palette.ink, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if shipment.stage == .ordered {
                Text("Tracking appears when the shop emails it")
                    .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
            }
        }
        .padding(14)
    }

    /// Ordered → Shipped → Out for delivery → Delivered, four short bars.
    private var progress: some View {
        let done = shipment.stage.rawValue
        let tint = shipment.stage == .delivered ? Tone.good.ink : Tone.info.ink
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                ForEach(Shipment.Stage.allCases, id: \.self) { stage in
                    Capsule().fill(stage.rawValue <= done ? tint : Color(hex: 0xDCE2E1)).frame(height: 4)
                }
            }
            HStack(spacing: 4) {
                ForEach(Shipment.Stage.allCases, id: \.self) { stage in
                    Text(stage.title)
                        .font(.system(size: 11, weight: stage == shipment.stage ? .semibold : .regular))
                        .foregroundStyle(stage == shipment.stage ? tint : Palette.ink2)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: stage == .delivered ? .trailing : .leading)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(shipment.stage.title)
    }
}

// MARK: Labels on rows

extension MailMessage {
    /// What an email asks of you, as a short word on the row: Sign, Bill due, Package or Paid.
    var actionLabel: (text: String, tone: RowLabel.Kind)? {
        guard folder == .inbox || folder == .later else { return nil }
        let t = (subject + " " + snippet).lowercased()
        let domain = from.address.split(separator: "@").last.map { $0.lowercased() } ?? ""
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        if domain.contains("docusign") || domain.contains("hellosign") || domain.contains("dropboxsign")
            || has(["please sign", "ready for signature", "signature requested", "review and sign", "sign the document", "needs your signature"]) {
            return ("Sign", .neutral)
        }
        if has(["payment due", "bill is due", "invoice is due", "past due", "overdue", "due date", "your bill is ready"]) {
            return ("Bill due", .warn)
        }
        if has(["out for delivery", "has shipped", "was delivered", "has been delivered", "arriving today", "delivery attempt",
                "ready for pickup", "your package", "your order has shipped", "tracking number"]) {
            return ("Package", .info)
        }
        if has(["payment received", "payout", "you were paid", "payment sent", "refund", "you received"]) {
            return ("Paid", .good)
        }
        return nil
    }
}

/// A small word tag at the end of a row, in a calm colour.
struct RowLabel: View {
    enum Kind { case neutral, info, warn, good }
    let text: String
    let kind: Kind

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .lineLimit(1)
            .fixedSize()
    }

    private var ink: Color {
        switch kind {
        case .neutral: return Color(hex: 0x2A3335)
        case .info: return Tone.info.ink
        case .warn: return Tone.warn.ink
        case .good: return Tone.good.ink
        }
    }

    private var fill: Color {
        switch kind {
        case .neutral: return Color(hex: 0xEEF1F0)
        case .info: return Tone.info.fill()
        case .warn: return Tone.warn.fill()
        case .good: return Tone.good.fill()
        }
    }
}

// MARK: One-tap codes in the list

/// Settings › Appearance › "Tap a code email to copy the code" (off until turned on): a sign-in code email
/// shows its code on the row, and tapping it copies the code instead of opening the email.
enum TapToCopyCodes {
    static let key = "tapToCopyCodes"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}

extension Notification.Name {
    /// Posted with the code after a one-tap copy from the list, for the small "Copied" note.
    static let mailboxCopiedCode = Notification.Name("mailboxCopiedCode")
}

extension MailMessage {
    /// The code in an email that's only there to give you a code (sign-in, verification), else nil.
    var oneTapCode: String? {
        guard folder != .spam, folder != .trash, Categorizer.isLoginCode(subject: subject, snippet: snippet) else { return nil }
        let text = snippet + "\n" + (searchText ?? "")
        return KeyFacts.extract(subject: subject, text: text).first { $0.hasPrefix("Code ") }.map { String($0.dropFirst(5)) }
    }
}

enum CodeCopier {
    @MainActor static func copy(_ code: String, from message: MailMessage, model: MailboxModel) {
        Clipboard.copy(code)
        model.markRead(message)
        NotificationCenter.default.post(name: .mailboxCopiedCode, object: code)
    }
}

/// The code on the row, as a small button: one tap copies it.
struct RowCodeButton: View {
    let code: String
    let message: MailMessage
    @Environment(MailboxModel.self) private var model

    var body: some View {
        Button { CodeCopier.copy(code, from: message, model: model) } label: {
            HStack(spacing: 4) {
                Text(code).font(.system(size: 12, weight: .bold).monospacedDigit())
                Image(systemName: "doc.on.doc").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 8)
            .frame(minHeight: 24)
            .background(Palette.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copy the code")
        .accessibilityLabel("Copy code \(code)")
    }
}

/// "Copied 221614", shown briefly at the bottom of the list after a one-tap copy.
struct CopiedCodeNote: View {
    @State private var code: String?

    var body: some View {
        ZStack {
            if let code {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    Text("Copied \(code)").font(.system(size: 14.5, weight: .semibold)).monospacedDigit()
                }
                .foregroundStyle(Tone.good.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .toneBlock(.good)
                .shadow(color: Color(hex: 0x102828).opacity(0.12), radius: 16, y: 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: code)
        .onReceive(NotificationCenter.default.publisher(for: .mailboxCopiedCode)) { note in
            guard let c = note.object as? String else { return }
            code = c
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { if code == c { code = nil } }
        }
        .allowsHitTesting(false)
    }
}
