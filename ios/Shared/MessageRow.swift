import SwiftUI
import MailboxCore

struct MessageRow: View {
    let message: MailMessage

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack(alignment: .topLeading) {
                Avatar(address: message.from)
                if !message.isRead {
                    Circle()
                        .fill(Palette.ink)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(Palette.paper, lineWidth: 2))
                        .offset(x: -2, y: -2)
                        .accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(message.from.displayName)
                        .font(.system(.body, weight: message.isRead ? .medium : .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if message.isFlagged {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(Palette.snooze)
                            .accessibilityLabel("Starred")
                    }
                    Spacer(minLength: 8)
                    if message.folder == .later, let until = message.snoozedUntil {
                        Label(Formatters.wake(until), systemImage: "clock.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(Palette.snoozeInk)
                            .lineLimit(1)
                    } else {
                        Text(Formatters.shortDate(message.date))
                            .font(.system(.caption, weight: .medium))
                            .foregroundStyle(Palette.ink3)
                    }
                }
                Text(message.subject)
                    .font(.system(.subheadline, weight: message.isRead ? .regular : .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(message.gist ?? message.snippet)
                    .font(.system(.subheadline))
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if message.category == .important || message.category == .alert || message.hasAttachments || message.isNewSender {
                    HStack(spacing: 6) {
                        if message.category == .alert { Tag(text: "Account & money", color: Palette.color(for: .alert), symbol: "creditcard.fill") }
                        if message.category == .important { Tag(text: "Important", color: Palette.trash) }
                        if message.isNewSender { Tag(text: "New sender", color: Palette.blue, symbol: "person.crop.circle.badge.questionmark") }
                        if message.hasAttachments { Tag(text: "Attachment", color: Palette.ink2, symbol: "paperclip") }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Swipe right to archive, left to snooze.")
    }
}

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
