import SwiftUI
import MailboxCore

struct MessageRow: View {
    let message: MailMessage

    /// Short label shown beside the time, only when it carries meaning.
    private var label: (String, Color)? {
        if message.folder == .later, let until = message.snoozedUntil { return (Formatters.wake(until), Palette.snoozeInk) }
        if message.isNewSender { return ("New sender", Palette.blue) }
        switch message.category {
        case .alert: return ("Money", Palette.color(for: .alert))
        case .important: return ("Important", Color(hex: 0xA8331F))
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Unread: an 8pt blue dot in its own gutter, never on top of the avatar.
            Circle()
                .fill(message.isRead ? Color.clear : Palette.blue)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Avatar(address: message.from, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(message.from.displayName)
                        .font(.system(size: 16, weight: message.isRead ? .medium : .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if message.isFlagged {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(Palette.snoozeInk)
                            .accessibilityLabel("Starred")
                    }
                    if message.hasAttachments {
                        Image(systemName: "paperclip").font(.caption2).foregroundStyle(Palette.ink2)
                            .accessibilityLabel("Has attachment")
                    }
                    Spacer(minLength: 6)
                    if let label {
                        Text(label.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(label.1).lineLimit(1)
                            .fixedSize()
                    }
                    if message.folder != .later {
                        Text(Formatters.shortDate(message.date))
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink2)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                // One line: the summary if we have one, otherwise the subject.
                Text(message.gist ?? message.subject)
                    .font(.system(size: 15, weight: message.isRead ? .regular : .medium))
                    .foregroundStyle(message.isRead ? Palette.ink2 : Palette.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 76)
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
    private var files: [AttachmentInfo] { message.attachments ?? [] }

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
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(message.isRead ? Color.clear : Palette.blue)
                .frame(width: 8, height: 8)
                .padding(.top, 15)
                .accessibilityHidden(true)
            Avatar(address: message.from, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message.from.displayName)
                        .font(.system(size: 14, weight: message.isRead ? .medium : .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if message.isFlagged {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Palette.snoozeInk)
                    }
                    Spacer(minLength: 6)
                    if !hovering {
                        Text(message.folder == .later ? "" : Formatters.shortDate(message.date))
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.ink2)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                Text(message.subject.isEmpty ? "(no subject)" : message.subject)
                    .font(.system(size: 14, weight: message.isRead ? .regular : .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(message.gist ?? message.snippet)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(1)
                if tag != nil || !files.isEmpty {
                    HStack(spacing: 6) {
                        if let tag {
                            Text(tag.0)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(tag.1)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(tag.2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        if let file = files.first {
                            HStack(spacing: 4) {
                                Image(systemName: "paperclip").font(.system(size: 10, weight: .semibold))
                                Text(files.count > 1 ? "\(file.filename) +\(files.count - 1)" : file.filename)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(hex: 0x3A393F))
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
                        }
                    }
                    .padding(.top, 5)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, hovering ? 92 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .background(selected ? Palette.sunk : (hovering ? Color(hex: 0xFAF9F7) : .clear),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .trailing) {
            if hovering {
                HStack(spacing: 6) {
                    Button(action: onArchive) {
                        Image(systemName: message.folder == .inbox || message.folder == .later ? "checkmark" : "tray")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Palette.cream)
                            .frame(width: 38, height: 38)
                            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(message.folder == .inbox || message.folder == .later ? "Archive" : "Move to Inbox")
                    Button(action: onLater) {
                        Image(systemName: "clock")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.snoozeInk)
                            .frame(width: 38, height: 38)
                            .background(Palette.snoozeTint, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Later")
                }
                .padding(.trailing, 10)
                .transition(.opacity)
            }
        }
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
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// Undo bar shown after a swipe.
struct UndoToast: View {
    let action: PendingAction
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color)
            Text(action.label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(Palette.cream)
                .lineLimit(1)
            Spacer()
            Button("Undo", action: undo)
                .font(.system(.subheadline, weight: .bold))
                .foregroundStyle(Palette.cream)
                .frame(minWidth: 64, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .frame(minHeight: 56)
        .background(Palette.ink, in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 20, y: 10)
        .padding(.horizontal, Metrics.gutter)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var icon: String {
        switch action.kind {
        case .archive: return "checkmark.circle.fill"
        case .trash: return "trash.fill"
        case .spam: return "xmark.shield.fill"
        case .notSpam, .toInbox, .unsnooze: return "tray.fill"
        case .toNoise: return "tray.2.fill"
        case .snooze: return "clock.fill"
        }
    }

    private var color: Color {
        switch action.kind {
        case .archive: return Palette.archive
        case .trash: return Palette.trash
        case .spam: return Palette.list
        case .notSpam, .toInbox, .unsnooze: return Palette.blue
        case .toNoise: return Palette.list
        case .snooze: return Palette.snooze
        }
    }
}

struct EmptyState: View {
    let folder: MailFolder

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
        switch folder {
        case .inbox: return "sun.max.fill"
        case .later: return "clock.fill"
        case .noise: return "tray.2"
        case .archive: return "checkmark"
        case .spam: return "shield.lefthalf.filled"
        default: return folder.symbol
        }
    }

    private var title: String {
        switch folder {
        case .inbox: return "All caught up."
        case .later: return "Nothing snoozed."
        case .noise: return "No noise. Lovely."
        case .archive: return "Nothing archived yet."
        case .spam: return "No spam. Nice."
        default: return "Nothing here."
        }
    }

    private var subtitle: String {
        switch folder {
        case .inbox: return "Only people and money-or-security alerts make it here. Everything else waits in Noise."
        case .later: return "Swipe left on any email to bring it back when you’re ready."
        case .noise: return "Newsletters, promotions and automated mail land here — never in your Inbox."
        case .archive: return "Swipe right on an email to archive it from your inbox."
        case .spam: return "Junk we catch lands here, with a plain-English reason why."
        default: return ""
        }
    }
}
