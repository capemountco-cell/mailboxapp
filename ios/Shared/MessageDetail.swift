import SwiftUI
import MailboxCore
#if canImport(WebKit)
import WebKit
import QuickLook
#endif
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct MessageDetail: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let messageID: String
    var onSnooze: (MailMessage) -> Void
    var onReply: (MailMessage, String?) -> Void
    /// Mac: clears the open email after Archive/Trash (on iPhone the screen is popped instead).
    var onClose: () -> Void = {}
    /// Mac: single-key shortcuts (E, L, R, ⌫) are off while typing in search.
    var shortcutsEnabled = true
    /// iPhone: the emails around this one, for BlackBerry-style next / previous.
    var neighbors: [String] = []
    var onNavigate: (String) -> Void = { _ in }

    @State private var body_: MessageBody?
    /// Settings › Appearance: show emails as their sender designed them (off = plain text, no tracking).
    @AppStorage("showOriginalDesign") private var showOriginalDesign = false
    @State private var replies: [String] = []
    @State private var forwardDraft: ComposeDraft?

    /// On the Mac a forward opens in the main window's own compose panel; on iPhone as a sheet.
    private func openForward(_ d: ComposeDraft) {
        #if os(macOS)
        model.reopenedDraft = ReopenedDraft(draft: d)
        #else
        forwardDraft = d
        #endif
    }
    @State private var previewURL: URL?
    @State private var downloading: String?
    @State private var fileProblem: String?
    @State private var makeRule: MailMessage?
    @State private var replyTaps = 0
    /// Mac: the reply typed right under the email.
    @State private var inlineReply = ""
    @State private var inlineSending = false
    @State private var inlineNote: String?
    @State private var inlineSendLater = false
    @AppStorage("sendLaterEnabled") private var sendLaterEnabled = false
    @FocusState private var inlineFocused: Bool

    var body: some View {
        if let message = model.message(id: messageID) {
            content(message)
                .task(id: messageID) { await load(message) }
                .quickLookPreview($previewURL)
                .sheet(item: $makeRule) { MakeRuleSheet(message: $0).environment(model).dismissOnOutsideClick() }
        } else {
            VStack { Spacer(); EmptyState(folder: .inbox); Spacer() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.clear)
        }
    }

    private func load(_ message: MailMessage) async {
        body_ = nil
        replies = []
        model.markRead(message)
        let loaded = await model.body(for: message)
        body_ = loaded
        // Have the next two emails ready, so moving down is instant.
        if let i = neighbors.firstIndex(of: message.id) {
            model.prefetch(ids: Array(neighbors.dropFirst(i + 1).prefix(2)))
        }
        if message.folder != .spam && !isNotice(message) {
            replies = await model.quickReplies(for: message, body: loaded.plainText)
        }
    }

    @ViewBuilder private func content(_ message: MailMessage) -> some View {
        #if os(macOS)
        macContent(message)
        #else
        phoneContent(message)
        #endif
    }

    /// A no-reply notice: no Reply box or button, a quiet note instead (Settings › Appearance).
    private func isNotice(_ m: MailMessage) -> Bool { m.isNoReply && NoReplyCards.isOn }

    private func close() {
        #if os(macOS)
        onClose()
        #else
        dismiss()
        #endif
    }

    #if os(macOS)
    /// Mac: actions across the top, then the email (as in the design).
    private func macContent(_ m: MailMessage) -> some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                macToolbar(m, labels: true)
                macToolbar(m, labels: false)
            }
            .padding(.horizontal, 16)
            .frame(height: 64)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let tag = label(for: m) {
                        Text(tag.0)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tag.1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(tag.1.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(.bottom, 14)
                    }
                    labelledHeader(m)
                    if isNotice(m) { NoReplyNote().padding(.top, 14) }
                    VStack(alignment: .leading, spacing: 16) {
                        if m.folder == .spam { spamCard(m) }
                        if m.isNewSender { screenerCard(m) }
                        if m.unsubscribe != nil && m.folder != .spam { unsubscribeCard(m) }
                    }
                    .padding(.top, 16)
                    if let gist = m.gist, m.folder != .spam {
                        SummaryToggle(gist: gist, message: m).id(m.id).padding(.top, 20)
                    }
                    if m.folder != .spam {
                        KeyFactsRow(subject: m.subject, text: body_?.plainText ?? m.snippet, hideCode: bodyShowsCode(m)).padding(.top, 16)
                    }
                    bodyView(m).padding(.top, 24)
                    if m.folder != .spam && !isNotice(m) {
                        // Reply right under the email: no trip to a toolbar or a new window.
                        VStack(alignment: .leading, spacing: 10) {
                            if !replies.isEmpty {
                                FlowLayout(spacing: 8) {
                                    ForEach(replies, id: \.self) { r in
                                        Button { inlineReply = r; inlineFocused = true } label: {
                                            Text(r)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(Palette.ink)
                                                .padding(.horizontal, 16)
                                                .frame(minHeight: 38)
                                                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .help("Puts this in the reply box, ready to edit")
                                    }
                                }
                            }
                            // Type the reply right here: the text on top, a tidy action row inside the box.
                            // The expand icon opens the full reply window (Cc, subject, earlier message).
                            VStack(alignment: .leading, spacing: 0) {
                                TextField("Reply to \(m.from.displayName)…", text: $inlineReply, axis: .vertical)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1...8)
                                    .focused($inlineFocused)
                                    .padding(.horizontal, 14)
                                    .padding(.top, 12)
                                    .padding(.bottom, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .onSubmit { Task { await sendInline(m) } }
                                HStack(spacing: 4) {
                                    Spacer(minLength: 0)
                                    QuietIconButton(symbol: "arrow.up.left.and.arrow.down.right",
                                                    help: "Open the full reply window") {
                                        onReply(m, inlineReply.isEmpty ? nil : inlineReply); inlineReply = ""
                                    }
                                    SendButton(enabled: !inlineReply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                               sending: inlineSending) { Task { await sendInline(m) } }
                                        // Press and hold Send (right-click on Mac) to send the reply later.
                                        .contextMenu {
                                            if sendLaterEnabled && model.isPremium
                                                && !inlineReply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                Button { inlineSendLater = true } label: { Label("Send Later…", systemImage: "clock") }
                                            }
                                        }
                                        .sheet(isPresented: $inlineSendLater) {
                                            SendLaterPicker { date in
                                                inlineSendLater = false
                                                scheduleInline(m, at: date)
                                            }
                                            .sheetSize(520)
                                            .dismissOnOutsideClick()
                                        }
                                }
                                .padding(8)
                            }
                            .frame(maxWidth: .infinity)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .focusOutline(inlineFocused, radius: 8)
                            .contentShape(Rectangle())
                            .onTapGesture { inlineFocused = true }
                            if let inlineNote {
                                Text(inlineNote).font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(inlineNote.hasPrefix("Sent") || inlineNote.hasPrefix("Sends") ? Palette.blue : Palette.trash)
                            }
                        }
                        .padding(.top, 24)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 28)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.clear)
        .sheet(item: $forwardDraft) { ComposeView(draft: $0).environment(model).dismissOnOutsideClick() }
    }

    /// Sends the reply typed under the email, with the earlier message quoted below it like any reply.
    /// The quick reply, sent later from this device instead of now.
    private func scheduleInline(_ m: MailMessage, at date: Date) {
        let text = inlineReply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var d = ComposeDraft.reply(to: m, quick: text, quoted: body_?.plainText ?? m.snippet)
        d.sendAt = date
        model.scheduleSend(d, at: date)
        inlineReply = ""
        inlineNote = "Sends " + date.formatted(.dateTime.weekday(.abbreviated).hour().minute()) + ". Change it in Drafts."
    }

    private func sendInline(_ m: MailMessage) async {
        let text = inlineReply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !inlineSending, let account = model.account(for: m) ?? model.accounts.first else { return }
        let d = ComposeDraft.reply(to: m, quick: text, quoted: body_?.plainText ?? m.snippet)
        let outgoing = OutgoingMessage(
            from: EmailAddress(name: account.displayName == account.email ? "" : account.displayName, address: account.email),
            to: AddressParser.parseList(d.to), cc: [], subject: d.subject, body: d.fullBody,
            inReplyTo: d.inReplyTo, references: d.references)
        inlineSending = true
        inlineNote = nil
        do {
            try await model.sendWithUndo(outgoing, from: account, draft: d, saved: false)
            inlineReply = ""
            inlineNote = UndoSend.seconds > 0 ? nil : "Sent to \(m.from.displayName)"
        } catch {
            inlineNote = "Couldn’t send. Check your connection and try again."
        }
        inlineSending = false
    }

    /// The email toolbar. With room, buttons show their names; in a narrow window they become tidy icon squares
    /// (names stay in the tooltips), so nothing is ever squeezed out.
    @ViewBuilder private func macToolbar(_ m: MailMessage, labels: Bool) -> some View {
        HStack(spacing: 8) {
                // Actions start at the edge next to the list, where the pointer comes from.
                Button { model.perform(.archive, on: m); close() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                        if labels { Text("Archive").fixedSize(); KeyCap("E", dark: true) }
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, labels ? 14 : 0)
                    .frame(minWidth: 36)
                    .frame(height: 36)
                    .background(AccentFill(radius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .modifier(SingleKeyShortcut(key: "e", enabled: shortcutsEnabled))
                .help("Archive (E) — then the next email opens")
                macButton("Later", key: "L", labels: labels, symbol: "clock", tint: Palette.snoozeInk) { onSnooze(m) }
                    .modifier(SingleKeyShortcut(key: "l", enabled: shortcutsEnabled))
                if !isNotice(m) {
                    macButton("Reply", key: "R", labels: labels, symbol: "arrowshape.turn.up.left", tint: Palette.ink) { inlineFocused = true }
                        .modifier(SingleKeyShortcut(key: "r", enabled: shortcutsEnabled))
                }
                macButton("Forward", key: "F", labels: labels, symbol: "arrowshape.turn.up.right", tint: Palette.ink) { forward(m) }
                    .modifier(SingleKeyShortcut(key: "f", enabled: shortcutsEnabled))
                // BlackBerry: U flips opened / unopened.
                Button("") { model.markRead(m, !m.isRead) }
                    .modifier(SingleKeyShortcut(key: "u", enabled: shortcutsEnabled))
                    .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
                iconButton(m.isFlagged ? "star.fill" : "star", tint: m.isFlagged ? Palette.snoozeInk : Palette.ink,
                           help: m.isFlagged ? "Unstar (marks it not important)" : "Star (marks it important)") { model.toggleFlag(m) }
                Spacer(minLength: 8)
                if let i = neighbors.firstIndex(of: m.id), neighbors.count > 1 {
                    Text("\(i + 1) of \(neighbors.count)")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(Palette.ink2)
                    iconButton("chevron.up", tint: Palette.ink, help: "Previous email (P)") {
                        if i > 0 { onNavigate(neighbors[i - 1]) }
                    }
                    .disabled(i == 0)
                    iconButton("chevron.down", tint: Palette.ink, help: "Next email (N)") {
                        if i + 1 < neighbors.count { onNavigate(neighbors[i + 1]) }
                    }
                    .disabled(i + 1 >= neighbors.count)
                }
                moreMenu(m)
                Rectangle().fill(Palette.hairline).frame(width: 1, height: 22).padding(.horizontal, 4)
                // Risky actions live alone at the far end.
                iconButton(m.folder == .spam ? "flag.slash" : "flag", tint: Palette.ink,
                           help: m.folder == .spam ? "Not spam" : "Mark as spam") {
                    model.perform(m.folder == .spam ? .notSpam : .spam, on: m); close()
                }
                iconButton("trash", tint: Palette.trash, help: "Move to Trash (⌫)") {
                    model.perform(.trash, on: m); close()
                }
                .modifier(SingleKeyShortcut(key: .delete, enabled: shortcutsEnabled))
                    }
    }

    private func macButton(_ title: String, key: String, labels: Bool = true, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 13.5, weight: .medium)).foregroundStyle(tint)
                if labels { Text(title).fixedSize().foregroundStyle(Palette.ink); KeyCap(key) }
            }
            .font(.system(size: 13.5, weight: .medium))
            .padding(.horizontal, labels ? 12 : 0)
            .frame(minWidth: 36)
            .frame(height: 36)
            .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("\(title) (\(key))")
        .accessibilityLabel(title)
    }

    private func iconButton(_ symbol: String, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func moreMenu(_ m: MailMessage) -> some View {
        Menu {
            Button {
                Task {
                    let b = await model.body(for: m)
                    openForward(ComposeDraft.forward(m, body: b.plainText))
                }
            } label: { Label("Forward", systemImage: "arrowshape.turn.up.right") }
            Button { model.markRead(m, false); close() } label: { Label("Mark as Unread", systemImage: "envelope.badge") }
            if m.folder != .noise {
                Button { model.perform(.toNoise, on: m); close() } label: { Label("Move to Noise", systemImage: "tray.2") }
            }
            Button { makeRule = m } label: { Label("Make a rule…", systemImage: "line.3.horizontal.decrease.circle") }
            if m.unsubscribe != nil {
                Button {
                    Task { if case .openPage(let url) = await model.unsubscribe(from: m.from.address) { openURL(url) } }
                } label: { Label("Unsubscribe", systemImage: "envelope.badge.shield.half.filled") }
            }
            Divider()
            Button(role: .destructive) { model.setRule(.block, for: m.from.address); close() } label: {
                Label("Block \(m.from.displayName)", systemImage: "hand.raised")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(Palette.ink)
                .frame(width: 40, height: 40)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }
    #endif

    @ViewBuilder private func phoneContent(_ message: MailMessage) -> some View {
        // A full-width page (no rounded card) with a real toolbar at the very bottom.
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                labelledHeader(message)
                if isNotice(message) { NoReplyNote().padding(.top, 12) }
                VStack(alignment: .leading, spacing: 16) {
                    if message.folder == .spam { spamCard(message) }
                    if message.isNewSender { screenerCard(message) }
                    if message.unsubscribe != nil && message.folder != .spam { unsubscribeCard(message) }
                }
                .padding(.top, 16)
                if let gist = message.gist, message.folder != .spam {
                    SummaryToggle(gist: gist, message: message).id(message.id).padding(.top, 4)
                }
                if message.folder != .spam {
                    KeyFactsRow(subject: message.subject, text: body_?.plainText ?? message.snippet, hideCode: bodyShowsCode(message)).padding(.top, 12)
                }
                bodyView(message).padding(.top, 20)
                if !replies.isEmpty { quickReplies(message).padding(.top, 24) }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(AppBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar(message) }
        .sheet(item: $forwardDraft) { ComposeView(draft: $0).environment(model).dismissOnOutsideClick() }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
        .toolbar {
            if let i = neighbors.firstIndex(of: message.id), neighbors.count > 1 {
                ToolbarItem(placement: .principal) {
                    Text("\(i + 1) of \(neighbors.count)")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink2)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { onSnooze(message) } label: { Image(systemName: "clock").foregroundStyle(Palette.ink) }
                        .keyboardShortcut("l", modifiers: .command)
                        .accessibilityLabel("Later")
                    Button { if i > 0 { onNavigate(neighbors[i - 1]) } } label: { Image(systemName: "chevron.up").foregroundStyle(Palette.ink) }
                        .disabled(i == 0)
                        .accessibilityLabel("Previous email")
                    Button { if i + 1 < neighbors.count { onNavigate(neighbors[i + 1]) } } label: { Image(systemName: "chevron.down").foregroundStyle(Palette.ink) }
                        .disabled(i + 1 >= neighbors.count)
                        .accessibilityLabel("Next email")
                }
            } else {
                ToolbarItem(placement: .primaryAction) {
                    Button { onSnooze(message) } label: { Image(systemName: "clock").foregroundStyle(Palette.ink) }
                        .accessibilityLabel("Later")
                }
            }
        }
        .tint(Palette.ink)
    }

    /// Everything else you can do with an email, behind "More" in the bottom toolbar.
    @ViewBuilder private func phoneMoreMenu(_ message: MailMessage) -> some View {
        Button { model.perform(.archive, on: message); dismiss() } label: { Label("Archive", systemImage: "archivebox") }
            .keyboardShortcut("e", modifiers: .command)
        Button { model.toggleFlag(message) } label: { Label(message.isFlagged ? "Unstar" : "Star", systemImage: message.isFlagged ? "star.slash" : "star") }
        Button { model.markRead(message, false); dismiss() } label: { Label("Mark as Unread", systemImage: "envelope.badge") }
        if message.folder != .noise {
            Button { model.perform(.toNoise, on: message); dismiss() } label: { Label("Move to Noise", systemImage: "tray.2") }
        }
        Button { makeRule = message } label: { Label("Make a rule…", systemImage: "line.3.horizontal.decrease.circle") }
        if message.unsubscribe != nil {
            Button {
                Task { if case .openPage(let url) = await model.unsubscribe(from: message.from.address) { openURL(url) } }
            } label: { Label("Unsubscribe", systemImage: "envelope.badge.shield.half.filled") }
        }
        Divider()
        Button(role: .destructive) { model.setRule(.block, for: message.from.address); dismiss() } label: {
            Label("Block \(message.from.displayName)", systemImage: "hand.raised")
        }
        Button(role: .destructive) { model.perform(.trash, on: message); dismiss() } label: {
            Label("Move to Trash", systemImage: "trash")
        }
    }

    /// BlackBerry-style header: From / To / Subject / Sent as labelled lines on a glass card.
    /// Tap the From line for "everything from this sender" rules.
    private func labelledHeader(_ m: MailMessage) -> some View {
        VStack(spacing: 0) {
            Menu {
                Section("Everything from \(m.from.displayName)") {
                    Button { model.setRule(.inbox, for: m.from.address) } label: { Label("Always put in Inbox", systemImage: "tray") }
                    Button { model.setRule(.noise, for: m.from.address); dismiss() } label: { Label("Always send to Noise", systemImage: "tray.2") }
                    Button(role: .destructive) { model.setRule(.block, for: m.from.address); dismiss() } label: { Label("Block sender", systemImage: "hand.raised") }
                }
            } label: {
                headerLine("From") {
                    (Text(m.from.displayName).fontWeight(.semibold) + Text("  \(m.from.address)").foregroundColor(Palette.ink2))
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows options for this sender")
            Rectangle().fill(Palette.ink.opacity(0.06)).frame(height: 1)
            if !m.to.isEmpty {
                headerLine("To") { Text(m.to.map(\.displayName).joined(separator: ", ")) }
                Rectangle().fill(Palette.ink.opacity(0.06)).frame(height: 1)
            }
            headerLine("Subject") { Text(m.subject.isEmpty ? "(no subject)" : m.subject).fontWeight(.semibold) }
            Rectangle().fill(Palette.ink.opacity(0.06)).frame(height: 1)
            headerLine("Sent") { Text(m.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year().hour().minute())) }
        }
        // Plain information, not a control: no card, no shadow, no outer border, only faint row lines.
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.ink.opacity(0.08)).frame(height: 1) }
    }

    private func headerLine<V: View>(_ label: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).foregroundStyle(Palette.ink3).frame(width: 62, alignment: .leading)
            value().foregroundStyle(Palette.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 13.5))
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    /// Small meaning label beside the time (replaces the big pill above the title).
    private func label(for m: MailMessage) -> (String, Color)? {
        if m.folder == .later, let until = m.snoozedUntil { return ("Back \(Formatters.wake(until))", Palette.snoozeInk) }
        switch m.category {
        case .alert: return ("Alert", Palette.color(for: .alert))
        case .important: return ("Important", Color(hex: 0xA8331F))
        default: return nil
        }
    }

    private func header(_ m: MailMessage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(m.subject)
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.4)
                .lineSpacing(2)
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
            // Sender with their real address, so lookalikes stand out. Tap for sender rules.
            Menu {
                Section("Everything from \(m.from.displayName)") {
                    Button { model.setRule(.inbox, for: m.from.address) } label: { Label("Always put in Inbox", systemImage: "tray") }
                    Button { model.setRule(.noise, for: m.from.address); dismiss() } label: { Label("Always send to Noise", systemImage: "tray.2") }
                    Button(role: .destructive) { model.setRule(.block, for: m.from.address); dismiss() } label: { Label("Block sender", systemImage: "hand.raised") }
                }
            } label: {
                HStack(spacing: 12) {
                    Avatar(address: m.from, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.from.displayName).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text(m.from.address).font(.system(size: 14)).foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(Formatters.shortDate(m.date)).font(.system(size: 13)).foregroundStyle(Palette.ink2)
                        if let label = label(for: m) {
                            Text(label.0).font(.system(size: 12, weight: .semibold)).foregroundStyle(label.1)
                        }
                    }
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            #endif
            .accessibilityHint("Shows options for this sender")
            if !m.to.isEmpty {
                Text("To " + m.to.map(\.displayName).joined(separator: ", "))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(2)
            }
        }
    }

    private func screenerCard(_ m: MailMessage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Avatar(address: m.from, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("New sender").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text("Where should their emails go?").font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                    }
                }
                SenderChoice(
                    inbox: { model.setRule(.inbox, for: m.from.address) },
                    noise: { model.setRule(.noise, for: m.from.address); dismiss() },
                    block: { model.setRule(.block, for: m.from.address); dismiss() })
            }
        }
    }

    private func unsubscribeCard(_ m: MailMessage) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "envelope.badge.shield.half.filled").foregroundStyle(Palette.list)
            Text(model.unsubscribed.contains(m.from.address.lowercased()) ? "Unsubscribed. Anything else they send stays in Noise." : "Don’t want these?")
                .font(.system(.subheadline, weight: .medium)).foregroundStyle(Palette.ink)
            Spacer()
            if !model.unsubscribed.contains(m.from.address.lowercased()) {
                Button("Unsubscribe") {
                    Task {
                        if case .openPage(let url) = await model.unsubscribe(from: m.from.address) { openURL(url) }
                    }
                }
                .buttonStyle(SmallActionStyle(kind: .dark))
                .frame(width: 140)
            }
        }
        .padding(14)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).strokeBorder(Palette.hairline))
    }

    /// Same shape as the New sender card: an icon, a title with a grey line, then a tray of choices.
    private func spamCard(_ m: MailMessage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.shield")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 32, height: 32)
                        .background(Palette.sunk, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Why this is in Spam").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Palette.ink)
                        if m.spamReasons.isEmpty {
                            Text("It looked like unsolicited or deceptive mail.")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                        } else {
                            ForEach(m.spamReasons, id: \.self) { reason in
                                Text(reason).font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                Text("Links and images are hidden here to keep you safe.")
                    .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                ChoiceTray(choices: [
                    .init(title: "Not spam", symbol: "tray") { model.perform(.notSpam, on: m); dismiss() },
                    .init(title: "Delete", symbol: "trash") { model.perform(.trash, on: m); dismiss() },
                ])
            }
        }
    }

    /// The email's text already shows its code large with Copy, so the chip above would say it twice.
    private func bodyShowsCode(_ m: MailMessage) -> Bool {
        guard let b = body_ else { return false }
        if showOriginalDesign, m.folder != .spam, b.html != nil { return false }
        let text = b.plainText.isEmpty ? m.snippet : b.plainText
        return ReadableText.blocks(from: text).contains { if case .code = $0 { return true } else { return false } }
    }

    @ViewBuilder private func bodyView(_ m: MailMessage) -> some View {
        if let b = body_ {
            VStack(alignment: .leading, spacing: 16) {
                if showOriginalDesign, m.folder != .spam, let html = b.html {
                    HTMLView(html: html)
                        .frame(minHeight: 520)
                        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                } else {
                    ReadableBody(text: b.plainText.isEmpty ? m.snippet : b.plainText)
                }
                if !b.attachments.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(b.attachments.count == 1 ? "1 attachment" : "\(b.attachments.count) attachments")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.ink2)
                        ForEach(b.attachments, id: \.self) { a in attachmentRow(a, of: m) }
                        if let fileProblem {
                            Text(fileProblem).font(.system(size: 13)).foregroundStyle(Palette.trash)
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(m.snippet).font(.system(size: 17)).foregroundStyle(Palette.ink2)
                ProgressView().padding(.top, 8)
            }
        }
    }

    /// One attachment: a type tile (PDF, DOC…), the name, "PDF document · 240 KB". Tap to open it.
    private func attachmentRow(_ a: AttachmentInfo, of m: MailMessage) -> some View {
        Button {
            Task {
                fileProblem = nil
                downloading = a.filename
                defer { downloading = nil }
                do { previewURL = try await model.download(a, of: m) } catch {
                    fileProblem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t open that file."
                }
            }
        } label: {
            HStack(spacing: 12) {
                FileTypeTile(kind: a.kind)
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.filename)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(a.kind.description) · \(ByteCountFormatter.string(fromByteCount: Int64(a.size), countStyle: .file))")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 8)
                if downloading == a.filename {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(Palette.ink2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(a.kind.description), \(a.filename). Opens it.")
    }

    private func quickReplies(_ m: MailMessage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: "Quick reply · tap to edit, then send")
            ForEach(replies, id: \.self) { r in
                Button { onReply(m, r) } label: {
                    HStack(spacing: 10) {
                        Text(r).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right").font(.system(size: 15, weight: .semibold))
                    }
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(Palette.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    // 3.11:1 edge so it reads as a button (WCAG asks 3:1 for controls).
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: 0x968872), lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens a reply with this text, ready to edit")
            }
        }
    }

    /// iPhone: three actions at the very bottom — Forward, Reply (centre, the main one), More.
    /// Later sits at the top right; Archive is the first item in More (rows still swipe to archive).
    private func actionBar(_ m: MailMessage) -> some View {
        // Three buttons of the same height: round Forward and More either side of the main one.
        HStack(spacing: 8) {
            barButton("Forward", symbol: "arrowshape.turn.up.right") { forward(m) }
            Button {
                replyTaps += 1
                // A no-reply notice has nobody to write back to: its main button archives it instead.
                if isNotice(m) { model.perform(.archive, on: m); close() } else { onReply(m, nil) }
            } label: {
                Label(isNotice(m) ? "Archive" : "Reply", systemImage: isNotice(m) ? "checkmark" : "arrowshape.turn.up.left.fill")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(AccentFill(radius: 24))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .keyboardShortcut("r", modifiers: .command)
            .sensoryFeedback(.impact(weight: .light), trigger: replyTaps)
            Menu { phoneMoreMenu(m) } label: { barLabel("More", symbol: "ellipsis") }
                .accessibilityLabel("More: archive, move, unsubscribe, block, trash")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        // A plain white bar with a hairline on top, docked to the bottom edge (no floating card).
        .frame(maxWidth: .infinity)
        .background {
            ZStack(alignment: .top) {
                Color.white
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private func forward(_ m: MailMessage) {
        Task {
            let b = await model.body(for: m)
            openForward(ComposeDraft.forward(m, body: b.plainText))
        }
    }

    private func barButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { barLabel(title, symbol: symbol) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(title)
    }

    /// A round soft-grey button, the same height as the main one.
    private func barLabel(_ title: String, symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(Palette.ink)
            .frame(width: 48, height: 48)
            .background(Palette.sunk, in: Circle())
            .contentShape(Circle())
            .help(title)
    }

}

/// A one-key shortcut (like E for Archive) that is switched off while typing elsewhere.
struct SingleKeyShortcut: ViewModifier {
    let key: KeyEquivalent
    let enabled: Bool
    /// Off while a Mac panel (like New email) is open over the window, so typing never archives or deletes.
    @Environment(\.shortcutsSuspended) private var suspended
    func body(content: Content) -> some View {
        if enabled && !suspended { content.keyboardShortcut(key, modifiers: []) } else { content }
    }
}

private struct ShortcutsSuspendedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var shortcutsSuspended: Bool {
        get { self[ShortcutsSuspendedKey.self] }
        set { self[ShortcutsSuspendedKey.self] = newValue }
    }
}

struct ActionButton: View {
    let symbol: String
    let title: String
    let tint: Color
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                Text(title).font(.system(.caption, weight: .semibold))
            }
            .foregroundStyle(filled ? Palette.cream : tint)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(filled ? tint : tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - HTML (only when the reader asks for the original design)

#if os(iOS)
struct HTMLView: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: HTMLView.configuration())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        view.loadHTMLString(HTMLView.wrap(html), baseURL: nil)
    }
    func makeCoordinator() -> LinkOpener { LinkOpener() }
}
#elseif os(macOS)
struct HTMLView: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: HTMLView.configuration())
        view.navigationDelegate = context.coordinator
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {
        view.loadHTMLString(HTMLView.wrap(html), baseURL: nil)
    }
    func makeCoordinator() -> LinkOpener { LinkOpener() }
}
#endif

extension HTMLView {
    static func configuration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        return config
    }

    static func wrap(_ html: String) -> String {
        """
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:0;padding:12px;font:17px -apple-system,system-ui;background:#FFFDF8;color:#1E1A16;word-wrap:break-word}
        img{max-width:100%;height:auto} table{max-width:100% !important}</style></head><body>\(html)</body></html>
        """
    }
}

/// Opens tapped links in the browser instead of inside the email.
@MainActor
final class LinkOpener: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.navigationType == .linkActivated, let url = action.request.url else { return .allow }
        #if os(iOS)
        await UIApplication.shared.open(url)
        #elseif os(macOS)
        NSWorkspace.shared.open(url)
        #endif
        return .cancel
    }
}


/// The email's short summary. Off by default: a small outlined "Summary" button.
/// Tap it and the summary opens in place inside a no-fill outlined box; "Hide" closes it.
/// When summaries open on their own (Settings › Smart sorting). Off by default: tap Summary to see one.
enum SummaryAutoOpen: String, CaseIterable, Identifiable {
    case off, important, inbox, all
    static let key = "summaryAutoOpen"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .important: return "Important"
        case .inbox: return "Inbox"
        case .all: return "All"
        }
    }
    static var current: SummaryAutoOpen {
        SummaryAutoOpen(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .off
    }
    func applies(to m: MailMessage) -> Bool {
        switch self {
        case .off: return false
        case .important: return m.category == .important || m.isFlagged
        case .inbox: return m.folder == .inbox
        case .all: return true
        }
    }
}

struct SummaryToggle: View {
    let gist: String
    @State private var open: Bool

    init(gist: String, message: MailMessage? = nil) {
        self.gist = gist
        _open = State(initialValue: message.map { SummaryAutoOpen.current.applies(to: $0) } ?? false)
    }

    private var outline: Color { Palette.hairlineStrong }

    var body: some View {
        if open {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Summary", systemImage: "text.alignleft")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.blue)
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { open = false }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Hide")
                            Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.ink2)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide summary")
                }
                Text(gist)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(outline, lineWidth: 1))
            // Clicking anywhere on the open summary closes it, not just "Hide".
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { open = false } }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Closes the summary")
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .topLeading)),
                                    removal: .opacity))
        } else {
            Button {
                withAnimation(.easeOut(duration: 0.24)) { open = true }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "text.alignleft").font(.system(size: 13, weight: .semibold))
                    Text("Summary")
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.blue)
                .padding(.leading, 12)
                .padding(.trailing, 14)
                .frame(height: 36)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(outline, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Show summary")
        }
    }
}


/// The few things worth knowing at a glance, found on the device: a code, an amount due,
/// when a package arrives, a deadline to sign. Small outlined chips, like the Summary button.
/// Shows nothing when the email has none.
struct KeyFactsRow: View {
    let subject: String
    let text: String
    /// Leave out the "Copy code" chip when the email below already shows the code with its own Copy button.
    var hideCode = false
    @State private var copied = false

    var body: some View {
        let facts = KeyFacts.extract(subject: subject, text: text).filter { !(hideCode && $0.hasPrefix("Code ")) }
        if !facts.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chips(facts) }
                VStack(alignment: .leading, spacing: 8) { chips(facts) }
            }
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder private func chips(_ facts: [String]) -> some View {
        ForEach(facts, id: \.self) { fact in
            if fact.hasPrefix("Code ") {
                // One tap copies the code, ready to paste where it's asked for.
                let code = String(fact.dropFirst(5))
                Button {
                    Clipboard.copy(code)
                    withAnimation(.snappy) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation(.snappy) { copied = false } }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 12, weight: .bold))
                        Text(copied ? "Copied" : "Copy").font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        Text(code).font(.system(size: 14, weight: .bold).monospacedDigit())
                    }
                    // Outlined like the small buttons in Noise: calm, not a dark block.
                    // Turns solid green once copied.
                    .foregroundStyle(copied ? Color.white : Palette.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(copied ? Palette.moneyInk : Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(copied ? Color.clear : Palette.hairlineStrong))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .fixedSize()
                .help("Copy \(code)")
                .accessibilityLabel(copied ? "Copied \(code)" : "Copy code \(code)")
            } else {
                factChip(fact)
            }
        }
    }

    private func factChip(_ fact: String) -> some View {
            HStack(spacing: 6) {
                Image(systemName: icon(for: fact)).font(.system(size: 12, weight: .semibold))
                Text(fact).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairlineStrong))
            .fixedSize()
            .accessibilityElement(children: .combine)
    }

    private func icon(for fact: String) -> String {
        if fact.hasPrefix("Code") { return "key" }
        if fact.hasPrefix("Sign") { return "signature" }
        if fact.hasPrefix("Arrives") || fact.hasPrefix("Out for") || fact.hasPrefix("Delivered") { return "shippingbox" }
        if fact.hasPrefix("Total") { return "receipt" }
        return "calendar"
    }
}


/// Copies text to the system clipboard on iPhone and Mac.
enum Clipboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
