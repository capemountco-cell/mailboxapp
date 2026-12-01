import SwiftUI
import MailboxCore

/// By default only emails that matter get a coloured circle: important, and money & security.
enum AvatarPolicy {
    static let key = "showAllSenderInitials"
    static func shows(_ m: MailMessage, all: Bool) -> Bool {
        all || m.category == .important || m.category == .alert
    }
}

enum CompactList { static let key = "compactList" }

/// BlackBerry-style dense row: time · sender · subject on one line, with small status marks.
struct CompactRow: View {
    #if os(macOS)
    static let senderWidth: CGFloat = 120
    static let rowHeight: CGFloat = 28
    #else
    static let senderWidth: CGFloat = 90
    static let rowHeight: CGFloat = 34
    #endif
    let message: MailMessage
    /// The row you are on: a white card with a theme-coloured outline; the text keeps its normal colours.
    var selected = false
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    private var accent: Color { Color(hex: BackgroundTheme.effective(themeRaw, premium: premium).selection) }
    @Environment(MailboxModel.self) private var model
    /// Small icons at the end of a row (bank, bill due, package, sign, important). Off unless turned on in Settings.
    @AppStorage("showRowIcons") private var showRowIcons = false

    private var timeText: String {
        if message.folder == .later, let until = message.snoozedUntil { return Formatters.wake(until) }
        return message.date.formatted(date: .omitted, time: .shortened)
    }

    private var statusSymbol: String {
        if message.folder == .sent { return "checkmark" }
        if message.folder == .later { return "clock" }
        return message.isRead ? "envelope.open" : "envelope.fill"
    }

    private var statusLabel: String {
        if message.folder == .sent { return "Sent" }
        if message.folder == .later { return "Snoozed" }
        return message.isRead ? "Opened" : "Unopened"
    }

    var body: some View {
        HStack(spacing: 8) {
            if model.showsAccountDots {
                Circle().fill(AccountColor.of(model.account(for: message))).frame(width: 6, height: 6)
                    .accessibilityLabel(model.account(for: message)?.email ?? "")
            }
            // BlackBerry-style status mark: closed envelope = unopened, open = read, check = sent.
            Image(systemName: statusSymbol)
                .font(.system(size: 12, weight: message.isRead ? .regular : .semibold))
                .foregroundStyle(selected ? accent : (message.isRead && message.folder != .sent ? Palette.ink3 : Palette.blue))
                .frame(width: 16)
                .accessibilityLabel(statusLabel)
            Text(timeText)
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(Palette.ink2)
                .frame(width: 54, alignment: .leading)
                .lineLimit(1)
            Text(message.folder == .sent ? "To: " + (message.to.first?.displayName ?? "") : message.from.displayName)
                .font(.system(size: 13.5, weight: message.isRead ? .regular : .bold))
                .foregroundStyle(message.isRead ? Color(hex: 0x2A3335) : Palette.ink)
                .frame(width: CompactRow.senderWidth, alignment: .leading)
                .lineLimit(1)
            Text(message.subject.isEmpty ? "(no subject)" : message.subject)
                .font(.system(size: 13.5, weight: message.isRead ? .regular : .semibold))
                .foregroundStyle(message.isRead ? Color(hex: 0x2A3335) : Palette.ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let first = message.attachments?.first {
                FileTypeBadge(kind: first.kind)
            }
            if showRowIcons, let icon = message.actionGlyph {
                Glyph(icon.name, size: 15).foregroundStyle(Palette.importantInk)
                    .accessibilityElement()
                    .accessibilityLabel(icon.label)
            } else if showRowIcons && message.category == .important && !message.isRead {
                Glyph("mb-important", size: 13).foregroundStyle(Palette.importantInk)
                    .accessibilityElement()
                    .accessibilityLabel("Important")
            }
        }
        .frame(minHeight: CompactRow.rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(statusLabel). \(message.from.displayName). \(message.subject).")
    }
}

struct MessageRow: View {
    let message: MailMessage
    @AppStorage(AvatarPolicy.key) private var allAvatars = false

    private var timeText: String {
        if message.folder == .later, let until = message.snoozedUntil { return Formatters.wake(until) }
        return Formatters.shortDate(message.date)
    }

    /// Calm iPhone row, matching the Mac: sender + time, subject, one grey summary line.
    /// No tags, no arrow. Initials only for emails that matter (or all, if turned on in Settings).
    var body: some View {
        let showAvatar = AvatarPolicy.shows(message, all: allAvatars)
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(message.isRead ? Color.clear : Palette.blue)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
                .accessibilityHidden(true)
            if showAvatar {
                Avatar(address: message.from, size: 36)
            } else {
                Color.clear.frame(width: 36, height: 1)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message.from.displayName)
                        .font(.system(size: 16, weight: message.isRead ? .medium : .bold))
                        .foregroundStyle(message.isRead ? Color(hex: 0x3A393F) : Palette.ink)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if message.isFlagged {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Palette.ink3)
                            .accessibilityLabel("Starred")
                    }
                    if let first = message.attachments?.first {
                        FileTypeBadge(kind: first.kind)
                    } else if message.hasAttachments {
                        Glyph("mb-attachment", size: 13).foregroundStyle(Palette.ink3)
                            .accessibilityElement()
                            .accessibilityLabel("Has attachment")
                    }
                    Spacer(minLength: 6)
                    Text(timeText)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink2)
                        .lineLimit(1)
                        .fixedSize()
                }
                Text(message.subject.isEmpty ? "(no subject)" : message.subject)
                    .font(.system(size: 15, weight: message.isRead ? .regular : .semibold))
                    .foregroundStyle(message.isRead ? Color(hex: 0x3A393F) : Palette.ink)
                    .lineLimit(1)
                Text(message.gist ?? message.snippet)
                    .font(.system(size: 14.5))
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.isRead ? "" : "Unread. ")\(message.from.displayName). \(message.subject). \(message.gist ?? message.snippet)")
        .accessibilityHint("Swipe right to archive, left to snooze.")
    }
}

#if os(macOS)
/// Mac row: tinted initials, name, subject, one-line summary and tags. Hover it and
/// Archive / Later appear at its right end — zero travel to triage (Fitts's law).
struct MacMessageRow: View {
    let message: MailMessage
    let selected: Bool
    var onArchive: () -> Void = {}
    var onLater: () -> Void = {}
    @State private var hovering = false
    @AppStorage(AvatarPolicy.key) private var allAvatars = false
    private var files: [AttachmentInfo] { message.attachments ?? [] }

    private var timeText: String {
        if message.folder == .later, let until = message.snoozedUntil { return Formatters.wake(until) }
        return Formatters.shortDate(message.date)
    }

    private func rowButton(_ symbol: String, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(Palette.paper, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var tag: (String, Color, Color)? {
        if message.folder == .later, let until = message.snoozedUntil { return ("Back \(Formatters.wake(until))", Palette.snoozeInk, Palette.snoozeTint) }
        if message.isNewSender { return ("New sender", Color(hex: 0x1F4FB8), Color(hex: 0xE3EBFD)) }
        switch message.category {
        case .important: return ("Important", Palette.importantInk, Palette.importantTint)
        case .alert: return ("Money & security", Palette.moneyInk, Palette.moneyTint)
        default: return nil
        }
    }

    var body: some View {
        // Calm row: one bold thing (unread sender), subject in regular, summary in grey.
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(message.isRead ? Color.clear : Palette.blue)
                .frame(width: 6, height: 6)
                .padding(.top, AvatarPolicy.shows(message, all: allAvatars) ? 14 : 7)
                .accessibilityHidden(true)
            if AvatarPolicy.shows(message, all: allAvatars) {
                Avatar(address: message.from, size: 34)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: 6) {
                    Text(message.from.displayName)
                        .font(.system(size: 14, weight: message.isRead ? .medium : .semibold))
                        .foregroundStyle(message.isRead ? Color(hex: 0x3A393F) : Palette.ink)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if message.isFlagged {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Palette.snoozeInk)
                    }
                    if let first = files.first {
                        FileTypeBadge(kind: first.kind)
                    }
                    Spacer(minLength: 6)
                    if hovering {
                        rowButton("checkmark", tint: Palette.ink,
                                  help: [.inbox, .later, .newsletters].contains(message.folder) ? "Archive" : "Move to Inbox", action: onArchive)
                        rowButton("clock", tint: Palette.snoozeInk, help: "Later", action: onLater)
                    } else {
                        Text(timeText)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.ink3)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .frame(height: 20)
                Text(message.subject.isEmpty ? "(no subject)" : message.subject)
                    .font(.system(size: 14))
                    .foregroundStyle(message.isRead ? Color(hex: 0x3A393F) : Palette.ink)
                    .lineLimit(1)
                Text(message.gist ?? message.snippet)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .background(selected ? Palette.raised : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.isRead ? "" : "Unread. ")\(message.from.displayName). \(message.subject). \(message.gist ?? message.snippet)")
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction(named: "Archive", onArchive)
        .accessibilityAction(named: "Later", onLater)
    }
}
#endif

struct Tag: View {
    let text: String
    let color: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.system(.caption2, weight: .bold))
        .tracking(0.3)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(color)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// "Sending to … · Undo", shown for a few seconds after Send (Settings › Writing › Undo send).
/// Same card as the swipe Undo bar, with a ring counting down. ⌘Z undoes it on a keyboard.
struct UndoSendBar: View {
    let item: QueuedSend
    let undo: () -> Void

    var body: some View {
        let tone = Tone.info
        HStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 0.1)) { context in
                let left = max(0, item.deadline.timeIntervalSince(context.date))
                ZStack {
                    Circle().stroke(tone.ink.opacity(0.18), lineWidth: 3)
                    Circle().trim(from: 0, to: left / Double(max(item.seconds, 1)))
                        .stroke(tone.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(left.rounded(.up)))").font(.system(size: 11, weight: .bold)).monospacedDigit()
                }
                .foregroundStyle(tone.ink)
                .frame(width: 26, height: 26)
                .accessibilityLabel("\(Int(left.rounded(.up))) seconds left to undo")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.to.isEmpty ? "Sending…" : "Sending to \(item.to)…")
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(1)
                if !item.subject.isEmpty {
                    Text(item.subject).font(.system(size: 12.5)).lineLimit(1)
                }
            }
            .foregroundStyle(tone.ink)
            Spacer(minLength: 12)
            Button(action: undo) {
                Text("Undo")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(tone.ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .keyboardShortcut("z", modifiers: .command)
            .frame(minHeight: 44)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(minHeight: 56)
        .frame(maxWidth: 440)
        .toneBlock(tone)
        .shadow(color: Color(hex: 0x102828).opacity(0.12), radius: 16, y: 6)
        .padding(.horizontal, Metrics.gutter)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Undo bar shown after a swipe.
struct UndoToast: View {
    let action: PendingAction
    let undo: () -> Void

    var body: some View {
        // A small white card: what just happened, and Undo. Calm, readable, out of the way.
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tone.ink)
                .frame(width: 28, height: 28)
            Text(action.label)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(tone.ink)
                .lineLimit(1)
            Spacer(minLength: 12)
            Button(action: undo) {
                Text("Undo")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(tone.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .frame(minHeight: 44)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(minHeight: 52)
        .frame(maxWidth: 440)
        .toneBlock(tone)
        .shadow(color: Color(hex: 0x102828).opacity(0.12), radius: 16, y: 6)
        .padding(.horizontal, Metrics.gutter)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var icon: String {
        switch action.kind {
        case .archive: return "checkmark.circle"
        case .trash: return "trash"
        case .spam: return "flag"
        case .notSpam, .toInbox, .unsnooze: return "tray"
        case .toNoise: return "tray.2"
        case .snooze: return "clock"
        }
    }

    /// Done and safe is green, gone is red, back later is amber, moved aside is neutral.
    private var tone: Tone {
        switch action.kind {
        case .archive, .notSpam, .toInbox, .unsnooze: return .good
        case .trash, .spam: return .bad
        case .snooze: return .warn
        case .toNoise: return .info
        }
    }
}

struct EmptyState: View {
    let folder: MailFolder
    /// The inbox tab that's open (Important, Alerts, Other); nil means All.
    var category: MailCategory? = nil

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Palette.color(for: folder).opacity(0.12)).frame(width: 120, height: 120)
                Image(systemName: symbol)
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(Palette.color(for: folder))
            }
            DisplayTitle(text: title, size: 26)
            Text(subtitle)
                .font(.system(.body))
                .foregroundStyle(Palette.ink2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private var symbol: String {
        if folder == .inbox, let category {
            switch category {
            case .important: return "star"
            case .alert: return "creditcard"
            default: return "bubble.left.and.bubble.right"
            }
        }
        switch folder {
        case .inbox: return "sun.max.fill"
        case .later: return "clock.fill"
        case .newsletters: return "newspaper"
        case .noise: return "tray.2"
        case .archive: return "checkmark"
        case .spam: return "flag.fill"
        default: return folder.symbol
        }
    }

    private var title: String {
        if folder == .inbox, let category {
            switch category {
            case .important: return "Nothing important right now."
            case .alert: return "No alerts."
            default: return "Nothing else for now."
            }
        }
        switch folder {
        case .inbox: return "All caught up."
        case .later: return "Nothing snoozed."
        case .newsletters: return "No newsletters yet."
        case .noise: return "No noise. Lovely."
        case .archive: return "Nothing archived yet."
        case .spam: return "No spam. Nice."
        default: return "Nothing here."
        }
    }

    private var subtitle: String {
        if folder == .inbox, let category {
            switch category {
            case .important: return "Emails that need a reply or come from people you know best show up here first."
            case .alert: return "Bank, payment and security emails land here: charges, bills due and new sign-ins."
            default: return "Everyday emails from people, nothing urgent, show up here."
            }
        }
        switch folder {
        case .inbox: return "Only people and money-or-security alerts make it here. Everything else waits in Noise."
        case .later: return "Swipe left on any email to bring it back when you’re ready."
        case .newsletters: return "Newsletters you subscribe to get their own place, apart from promotions. They never notify you."
        case .noise: return "Promotions and automated mail land here, never in your Inbox. Newsletters have their own place."
        case .archive: return "Swipe right on an email to archive it from your inbox."
        case .spam: return "Junk we catch lands here, with a plain-English reason why."
        default: return ""
        }
    }
}


extension MailMessage {
    /// What an email asks of you, shown as a small icon: sign, a package, a bill due, a payment, or a bank alert.
    var actionGlyph: (name: String, label: String)? {
        guard folder == .inbox || folder == .later else { return nil }
        let t = (subject + " " + snippet).lowercased()
        let domain = from.address.split(separator: "@").last.map { $0.lowercased() } ?? ""
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        if domain.contains("docusign") || domain.contains("hellosign") || domain.contains("dropboxsign")
            || has(["please sign", "ready for signature", "signature requested", "review and sign", "sign the document", "needs your signature"]) {
            return ("mb-sign-document", "Needs your signature")
        }
        if has(["payment due", "bill is due", "invoice is due", "past due", "overdue", "due date"]) {
            return ("mb-bill-due", "Bill due")
        }
        if has(["out for delivery", "has shipped", "was delivered", "arriving today", "delivery attempt", "ready for pickup", "your package", "your order has shipped"]) {
            return ("mb-package", "Package")
        }
        if has(["payment received", "payout", "you were paid", "payment sent", "refund", "you received"]) {
            return ("mb-payment", "Payment")
        }
        if category == .alert { return ("mb-banking", "Account alert") }
        return nil
    }
}
