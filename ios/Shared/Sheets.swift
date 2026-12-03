import SwiftUI
import MailboxCore
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Snooze

struct SnoozePicker: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let message: MailMessage
    @State private var customDate = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date()
    @State private var showCustom = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bring it back…")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Palette.ink)
                    Text(message.subject).font(.system(size: 14)).foregroundStyle(Palette.ink2).lineLimit(1)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(SnoozeOption.allCases) { option in
                        let date = option.wakeDate(from: Date())
                        Button {
                            model.perform(.snooze(date), on: message)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: option.symbol)
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                Text(option.title).font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(Formatters.wake(date)).font(.system(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Button { withAnimation { showCustom.toggle() } } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "calendar").font(.system(size: 20, weight: .medium)).foregroundStyle(Palette.ink)
                            Text("Pick a date").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Choose exactly when").font(.system(.caption)).foregroundStyle(Palette.ink2)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if showCustom {
                    Card {
                        VStack(spacing: 14) {
                            DatePicker("Bring back on", selection: $customDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                                .datePickerStyle(.graphical)
                                .tint(Palette.ink)
                            Button("Snooze until \(Formatters.wake(customDate))") {
                                model.perform(.snooze(customDate), on: message)
                                dismiss()
                            }
                            .buttonStyle(PillButtonStyle(kind: .primary))
                        }
                    }
                }
                Button("Cancel") { dismiss() }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
            }
            .padding(Metrics.gutter)
            .padding(.top, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppBackground())
        .sheetSize(nil)
        #if os(macOS)
        .frame(width: 440, height: 560)
        #endif
    }
}

// MARK: - Notification primer (shown before the system prompt)

struct NotificationPrimer: View {
    @Environment(MailboxModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A preview of what a Mailbox notification looks like, so the choice is concrete.
            HStack(alignment: .top, spacing: 10) {
                AppMark(size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Mailbox").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.ink)
                        Spacer()
                        Text("now").font(.system(size: 11.5)).foregroundStyle(Palette.ink3)
                    }
                    Text("DocuSign · Lease renewal").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("Sign by Friday to keep your current rent.").font(.system(size: 13)).foregroundStyle(Palette.ink2)
                }
            }
            .padding(12)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)

            Text("Only the emails that matter")
                .font(.system(size: 24, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Palette.ink)
                .padding(.top, 22)
            Text("Get a nudge for important email, bank, security and account alerts, and snoozed emails coming back. Newsletters and promotions never notify you.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            Button("Turn on notifications") { model.answerNotificationPrimer(allow: true) }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .padding(.top, 22)
            Button("Not now") { model.answerNotificationPrimer(allow: false) }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.ink2)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 40)
                .padding(.top, 6)
            Text("You can change this any time in Settings › Notifications.")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink3)
                .frame(maxWidth: .infinity)
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppBackground())
        .sheetSize(480)
        #if os(macOS)
        .frame(width: 420)
        #endif
    }
}

// MARK: - Compose

struct ComposeDraft: Identifiable {
    var id = UUID()
    /// True when this draft was reopened after the app closed unexpectedly.
    var recovered = false
    var to = ""
    var cc = ""
    /// Hidden copies: other people don't see these addresses.
    var bcc = ""
    var subject = ""
    /// What you write.
    var body = ""
    /// The earlier email being replied to or forwarded. Kept out of the typing area
    /// (shown folded underneath) and added below your text when it's sent or saved.
    var quoted = ""
    var inReplyTo: String?
    var references: [String] = []
    var accountID: String?
    /// Send later: when it goes out. Shown as a dashed pill on the email until you tap Schedule.
    var sendAt: Date?
    /// Bold, italic, underline and links in what you write (nil = plain text).
    var rich: [RichRun]?
    /// Files sent with it (the files themselves are kept with the draft on the device).
    var attachments: [DraftAttachment] = []

    /// The formatted version to send, or nil for plain text.
    var html: String? {
        guard let rich, RichText.hasFormatting(rich), RichText.plainText(rich) == body else { return nil }
        return RichText.html(rich, quoted: quoted)
    }

    /// Your text plus the earlier email: what gets saved and sent.
    var fullBody: String { quoted.isEmpty ? body : body + quoted }

    /// Splits saved text back into your part and the quoted earlier email.
    static func split(_ full: String) -> (body: String, quoted: String) {
        let markers = ["\n\n---------- Forwarded message ----------"]
        for m in markers { if let r = full.range(of: m) { return (String(full[..<r.lowerBound]), String(full[r.lowerBound...])) } }
        // Replies: "\n\nOn <date>, <name> <address> wrote:\n> …"
        if let r = full.range(of: #"\n\nOn [^\n]+ wrote:\n>"#, options: .regularExpression) {
            return (String(full[..<r.lowerBound]), String(full[r.lowerBound...]))
        }
        return (full, "")
    }

    init() {}
    /// A new email sent from a chosen account (nil = the default one).
    init(accountID: String?) { self.accountID = accountID }

    /// Reopens a saved draft.
    init(_ d: Draft, recovered: Bool = false) {
        id = d.id
        to = d.to
        cc = d.cc
        bcc = d.bcc ?? ""
        subject = d.subject
        let parts = ComposeDraft.split(d.body)
        body = parts.body
        quoted = parts.quoted
        inReplyTo = d.inReplyTo
        references = d.references
        accountID = d.accountID
        sendAt = d.sendAt
        rich = d.rich.flatMap { RichText.plainText($0) == parts.body ? $0 : nil }
        attachments = d.attachments ?? []
        self.recovered = recovered
    }

    static func forward(_ m: MailMessage, body: String) -> ComposeDraft {
        var d = ComposeDraft()
        d.subject = MessageComposer.forwardSubject(m.subject)
        let header = "\n\n---------- Forwarded message ----------\nFrom: \(m.from.displayName) <\(m.from.address)>\nDate: \(m.date.formatted(date: .abbreviated, time: .shortened))\nSubject: \(m.subject)\n\n"
        d.quoted = header + body
        d.accountID = m.accountID
        return d
    }

    static func reply(to m: MailMessage, quick: String?, quoted: String) -> ComposeDraft {
        var d = ComposeDraft()
        d.to = (m.replyTo ?? m.from).address
        d.subject = MessageComposer.replySubject(m.subject)
        d.body = quick ?? ""
        d.quoted = MessageComposer.quoted(quoted, from: m.from, date: m.date)
        d.inReplyTo = m.messageID.isEmpty ? nil : m.messageID
        d.references = m.references + (m.messageID.isEmpty ? [] : [m.messageID])
        d.accountID = m.accountID
        return d
    }
}

struct ComposeView: View {
    @Environment(MailboxModel.self) private var model
    @SheetDismiss private var dismiss
    @State var draft: ComposeDraft
    /// A note at the top, e.g. "Not sent. It’s back here to edit." after Undo.
    var notice: String? = nil
    @AppStorage("sendLaterEnabled") private var sendLaterEnabled = false
    @State private var showSendLater = false
    /// Bcc: opened from the arrow beside Cc.
    @State private var showBcc = false
    private var bccShown: Bool { showBcc || !draft.bcc.isEmpty }
    /// The typing area's formatting (bold, italic, underline, bullets, links).
    @State private var editor = RichTextController()
    @State private var showLink = false
    @State private var linkText = ""
    @State private var showFiles = false
    @State private var showPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var toPending = ""
    @State private var ccPending = ""
    @State private var bccPending = ""
    @State private var sending = false
    @State private var problem: String?
    @State private var savedAt: Date?
    @State private var versions: [DraftVersion] = []
    @State private var showVersions = false
    @State private var showRecoveredBanner = false
    @State private var confirmDiscard = false
    @State private var sent = false
    @FocusState private var focus: Field?
    @Environment(\.scenePhase) private var scenePhase
    @State private var saveFailed = false

    enum Field { case to, cc, bcc, subject, body }

    /// Saves to the device on every change (a few kilobytes, instant), so nothing is ever lost.
    private func saveNow() {
        guard !sent else { return }
        if let saved = model.saveDraft(draft) {
            savedAt = saved.updatedAt
            versions = saved.versions
            saveFailed = false
        } else {
            saveFailed = true
        }
    }

    private var account: MailAccount? {
        model.accounts.first { $0.id == draft.accountID } ?? model.shownAccount ?? model.accounts.first
    }

    /// Everyone in To, including an address still being typed after the chips.
    private var recipients: [EmailAddress] { AddressParser.parseList(joined(draft.to, toPending)) }
    /// Turns any half-typed To / Cc address into part of the draft.
    private func commitPending() {
        draft.to = joined(draft.to, toPending); toPending = ""
        draft.cc = joined(draft.cc, ccPending); ccPending = ""
        draft.bcc = joined(draft.bcc, bccPending); bccPending = ""
    }

    private func joined(_ list: String, _ pending: String) -> String {
        let p = pending.trimmingCharacters(in: CharacterSet(charactersIn: ",; ").union(.whitespacesAndNewlines))
        if p.isEmpty { return list }
        return list.isEmpty ? p : list + ", " + p
    }
    private var canSend: Bool {
        !recipients.isEmpty && recipients.allSatisfy { $0.address.contains("@") && $0.address.contains(".") } && !sending
    }

    @ViewBuilder private var composeHeader: some View {
        let title = draft.inReplyTo == nil ? (draft.quoted.isEmpty ? "New email" : "Forward") : "Reply"
        let blank = draft.to.isEmpty && draft.subject.isEmpty && draft.body.isEmpty
        #if os(macOS)
        // Mac: the title on the left; the saved state and the close button together on the right.
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.ink)
            Spacer()
            SaveStatus(savedAt: savedAt, blank: blank, failed: saveFailed)
            closeButton(size: 28)
        }
        .padding(.top, 16)
        .padding(.bottom, 12)
        #else
        // iPhone: the title on the left, a round close button in the middle, the saved state on the right.
        ZStack {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                SaveStatus(savedAt: savedAt, blank: blank, failed: saveFailed)
            }
            closeButton(size: 36)
        }
        .padding(.top, 16)
        .padding(.bottom, 12)
        #endif
    }

    private func closeButton(size: CGFloat) -> some View {
        Button { saveNow(); dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: size > 30 ? 13 : 11, weight: .bold)).foregroundStyle(Palette.ink)
                .frame(width: size, height: size)
                .background(Palette.sunk, in: Circle())
                .frame(width: size > 30 ? 44 : size + 4, height: size > 30 ? 44 : size + 4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Close (your draft is kept)")
        .accessibilityLabel("Close, keeping the draft")
        .keyboardShortcut(.cancelAction)
    }

    @ViewBuilder private var recipientFields: some View {
                    // To and Cc as outlined boxes; addresses become chips. Bcc opens from the arrow beside Cc.
                    VStack(spacing: 8) {
                        boxRow("TO") { RecipientBox(text: $draft.to, typing: $toPending, focus: $focus, field: .to) }
                        HStack(alignment: .top, spacing: 8) {
                            boxRow("CC") { RecipientBox(text: $draft.cc, typing: $ccPending, focus: $focus, field: .cc) }
                            Button {
                                withAnimation(.snappy) { showBcc.toggle() }
                                if showBcc { focus = .bcc }
                            } label: {
                                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink3)
                                    .rotationEffect(.degrees(bccShown ? 180 : 0))
                                    .frame(width: 24, height: 40).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(bccShown ? "Hide Bcc" : "Show Bcc")
                            .accessibilityLabel(bccShown ? "Hide Bcc" : "Show Bcc")
                            .disabled(!draft.bcc.isEmpty)
                        }
                        if bccShown {
                            boxRow("BCC") {
                                RecipientBox(text: $draft.bcc, typing: $bccPending, focus: $focus, field: .bcc,
                                             placeholder: "Hidden from everyone else")
                            }
                            .padding(.trailing, 32)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }

    }

    @ViewBuilder private var editorArea: some View {
        Group {
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.top, 14)
                    TextField("Subject", text: $draft.subject)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .focused($focus, equals: .subject)
                        .frame(minHeight: 46)
                    Rectangle().fill(Palette.hairline).frame(height: 1)

                    #if os(macOS)
                    // Formatting, always in reach on the Mac (⌘B, ⌘I, ⌘U, ⌘K work too).
                    FormatBar(controller: editor, dark: false, onLink: openLinkBox)
                        .padding(.top, 8)
                    #endif

                    // The typing area fills the space and scrolls by itself.
                    RichTextEditor(text: $draft.body, rich: $draft.rich, controller: editor)
                        .frame(maxHeight: .infinity)
                        #if os(iOS)
                        // While typing on iPhone: a dark formatting bar floats at the bottom of the text.
                        .overlay(alignment: .bottom) {
                            if editor.isFocused {
                                FormatBar(controller: editor, dark: true, onLink: openLinkBox)
                                    .padding(.bottom, 8)
                                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                            }
                        }
                        .animation(.snappy, value: editor.isFocused)
                        #endif

                    if !draft.attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(draft.attachments) { a in
                                    AttachmentChip(attachment: a) {
                                        withAnimation(.snappy) { draft.attachments.removeAll { $0.id == a.id } }
                                        model.removeAttachment(a, from: draft.id)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    if !draft.quoted.isEmpty {
                        QuotedFold(text: draft.quoted, isForward: draft.inReplyTo == nil)
                            .padding(.vertical, 10)
                    }
                    if let problem {
                        Text(problem)
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(Palette.trash)
                            .padding(.bottom, 8)
                    }

        }
    }

    @ViewBuilder private var composeFooter: some View {
        Group {
                    // Footer: from which account, quiet draft tools, then Send later and Send.
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, -Metrics.gutter)
                    HStack(spacing: 4) {
                        fromPicker
                        Spacer(minLength: 6)
                        footerIcon("trash", help: "Delete draft") { confirmDiscard = true }
                        #if os(iOS)
                        Menu {
                            Button { showPhotos = true } label: { Label("Photo or video", systemImage: "photo") }
                            Button { showFiles = true } label: { Label("File", systemImage: "doc") }
                        } label: {
                            Image(systemName: "paperclip").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink2)
                                .frame(width: 34, height: 34).contentShape(Rectangle())
                        }
                        .menuIndicator(.hidden)
                        .accessibilityLabel("Attach a file")
                        #else
                        footerIcon("paperclip", help: "Attach a file") { showFiles = true }
                        #endif
                        footerIcon("clock.arrow.circlepath", help: "Earlier versions") { showVersions = true }
                            .disabled(versions.count < 2)
                        sendControls
                    }
                    .padding(.vertical, 12)
        }
    }

    @ViewBuilder private var sendControls: some View {
                        if sendLaterEnabled && model.isPremium {
                            if draft.sendAt != nil {
                                // A time is set: a small dashed clock to change it.
                                Button { showSendLater = true } label: {
                                    Image(systemName: "clock.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(Palette.blue)
                                        .frame(width: 36, height: 36)
                                        .overlay(Circle().strokeBorder(Palette.blue.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                                        .contentShape(Circle())
                                }
                                .buttonStyle(PressableStyle())
                                .help("Change when it sends")
                                .accessibilityLabel("Change when it sends")
                            } else {
                                Button { showSendLater = true } label: {
                                    Text("Send later")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Palette.ink)
                                        .padding(.horizontal, 12)
                                        .frame(height: 36)
                                        .background(Color.white, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairlineStrong))
                                }
                                .buttonStyle(PressableStyle())
                                .disabled(!canSend)
                                .padding(.leading, 4)
                            }
                        }
                        if let at = draft.sendAt {
                            SendButton(enabled: canSend, sending: false, title: "Schedule") { schedule(at) }
                                .padding(.leading, 4)
                        } else {
                            SendButton(enabled: canSend, sending: sending) { Task { await send() } }
                                .padding(.leading, 4)
                                // Like iMessage: press and hold Send (right-click on Mac) to send it later instead.
                                .contextMenu {
                                    if sendLaterEnabled && model.isPremium {
                                        Button { showSendLater = true } label: { Label("Send Later…", systemImage: "clock") }
                                    }
                                }
                        }
    }

    private var composeCore: some View {
                VStack(alignment: .leading, spacing: 0) {
                    composeHeader
                    recipientFields
                    if let at = draft.sendAt {
                        SendTimePill(date: at, onChange: { showSendLater = true }, onClear: clearSendTime)
                            .padding(.top, 12)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    editorArea
                    composeFooter
                }
                .padding(.horizontal, Metrics.gutter)
            .background(Color.white.opacity(0.92))
            .background(AppBackground())
            .onAppear {
                if draft.to.isEmpty {
                    focus = .to
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { editor.focus() }
                }
                model.openedDraft(draft.id)
                showRecoveredBanner = draft.recovered
                saveNow()
            }
            .onChange(of: draft.to) { _, _ in saveNow() }
            .onChange(of: draft.cc) { _, _ in saveNow() }
            .onChange(of: draft.bcc) { _, _ in saveNow() }
            .onChange(of: draft.subject) { _, _ in saveNow() }
            .onChange(of: draft.body) { _, _ in saveNow() }
            .onChange(of: draft.rich) { _, _ in saveNow() }
            .onChange(of: draft.attachments) { _, _ in saveNow() }
            .onChange(of: photoItems) { _, items in addPhotos(items) }
    }

    var body: some View {
        Group {
            composeCore
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { addFiles(urls) }
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: 10,
                          matching: .any(of: [.images, .videos]))
            .alert("Add a link", isPresented: $showLink) {
                TextField("example.com", text: $linkText)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                Button("Add") { editor.setLink(linkText) }
                if editor.onLink { Button("Remove link", role: .destructive) { editor.setLink("") } }
                Button("Cancel", role: .cancel) { editor.focus() }
            } message: {
                Text("The selected words open this address.")
            }
            .onChange(of: scenePhase) { _, phase in
                // Leaving the app (or the screen locking): save and copy to the Drafts folder right away.
                if phase != .active { saveNow(); model.syncDraftSoon(draft.id, immediately: true) }
            }
            .onDisappear {
                if !sent { saveNow(); model.closedDraft(draft.id) }
            }
            .overlay(alignment: .top) {
                if let notice, !showRecoveredBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 14, weight: .bold))
                        Text(notice).font(.system(size: 14, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Tone.info.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .toneBlock(.info)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                }
                if showRecoveredBanner {
                    RecoveredBanner { withAnimation { showRecoveredBanner = false } }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showVersions) {
                DraftVersionsView(versions: versions) { v in
                    draft.subject = v.subject
                    let parts = ComposeDraft.split(v.body)
                    draft.rich = nil
                    draft.body = parts.body
                    draft.quoted = parts.quoted
                    showVersions = false
                }
                .dismissOnOutsideClick()
            }
            .confirmationDialog("Delete this draft?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Delete draft", role: .destructive) {
                    sent = true
                    model.discardDraft(draft.id)
                    dismiss()
                }
            } message: {
                Text("It will be removed from this device and your Drafts folder.")
            }
        }
        .sheet(isPresented: $showSendLater) {
            SendLaterPicker { date in
                // Picking a time doesn't send anything yet: it shows on the email, and Send becomes Schedule.
                showSendLater = false
                withAnimation(.snappy) { draft.sendAt = date }
                if wasScheduled { model.scheduleSend(draft, at: date) }
            }
            .sheetSize(520)
            .dismissOnOutsideClick()
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 600, minHeight: 560, idealHeight: 640)
        #endif
    }

    /// Which account this goes from: a small chip with the account's initial.
    /// A small capital label on the left (TO, CC, BCC) and the boxed field.
    private func boxRow<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Palette.ink2)
                .frame(width: 30, alignment: .leading).padding(.top, 13)
            content()
        }
    }

    private func openLinkBox() {
        linkText = editor.prepareLink()
        showLink = true
    }

    /// Files picked in Files (or Finder on the Mac).
    private func addFiles(_ urls: [URL]) {
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { problem = "Couldn’t add \(url.lastPathComponent)."; continue }
            addData(data, name: url.lastPathComponent, type: UTType(filenameExtension: url.pathExtension))
        }
    }

    private func addPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                let type = item.supportedContentTypes.first
                let ext = type?.preferredFilenameExtension ?? "jpg"
                let isVideo = type?.conforms(to: .movie) ?? false
                addData(data, name: "\(isVideo ? "Video" : "Photo") \(draft.attachments.count + 1).\(ext)", type: type)
            }
            photoItems = []
        }
    }

    /// Gmail and most providers take up to 25 MB per email.
    private func addData(_ data: Data, name: String, type: UTType?) {
        let total = draft.attachments.reduce(0) { $0 + $1.size } + data.count
        guard total <= 25_000_000 else { problem = "Files can add up to 25 MB per email. \(name) is too big to add."; return }
        guard let a = model.addAttachment(data, filename: name, mimeType: type?.preferredMIMEType ?? "application/octet-stream",
                                          to: draft.id) else {
            problem = "Couldn’t add \(name)."
            return
        }
        problem = nil
        withAnimation(.snappy) { draft.attachments.append(a) }
    }

    @ViewBuilder private var fromPicker: some View {
        let label = HStack(spacing: 6) {
            Text(String((account?.email ?? "?").prefix(1)).uppercased())
                .font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(AccountColor.of(account), in: Circle())
            Text(account?.email ?? "No account").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                .lineLimit(1).truncationMode(.middle)
                #if os(iOS)
                .frame(maxWidth: 120, alignment: .leading)
                #endif
            if model.accounts.count > 1 {
                Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Palette.ink2)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
        if model.accounts.count > 1 {
            Menu {
                ForEach(model.accounts) { a in
                    Button(a.email) { draft.accountID = a.id }
                }
            } label: { label }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Send from \(account?.email ?? "")")
        } else {
            label
        }
    }

    private func footerIcon(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink2)
                .frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder private func field<Trailing: View>(_ label: String, text: Binding<String>, field: Field, email: Bool,
                                       @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(Palette.ink3)
                .frame(width: 64, alignment: .leading)
            TextField("", text: text)
                .font(.system(.body))
                .foregroundStyle(Palette.ink)
                .textFieldStyle(.plain)
                .focused($focus, equals: field)
                #if os(iOS)
                .keyboardType(email ? .emailAddress : .default)
                .textInputAutocapitalization(email ? .never : .sentences)
                #endif
                .autocorrectionDisabled(email)
                .frame(minHeight: 52)
            trailing()
        }
        Divider().overlay(Palette.hairline)
    }

    /// Reopened from Drafts already scheduled: changes to its time apply straight away.
    private var wasScheduled: Bool { model.drafts.first(where: { $0.id == draft.id })?.sendAt != nil }

    private func schedule(_ date: Date) {
        commitPending()
        saveNow()
        model.scheduleSend(draft, at: date)
        sent = true
        model.closedDraft(draft.id)
        dismiss()
    }

    private func clearSendTime() {
        withAnimation(.snappy) { draft.sendAt = nil }
        if wasScheduled { model.cancelScheduledSend(draft.id) }
    }

    private func send() async {
        guard let account else { problem = "Add an email account first."; return }
        commitPending()
        sending = true
        problem = nil
        let outgoing = OutgoingMessage(
            from: EmailAddress(name: account.displayName == account.email ? "" : account.displayName, address: account.email),
            to: recipients, cc: AddressParser.parseList(joined(draft.cc, ccPending)),
            bcc: AddressParser.parseList(joined(draft.bcc, bccPending)), subject: draft.subject, body: draft.fullBody,
            inReplyTo: draft.inReplyTo, references: draft.references,
            html: draft.html, attachments: model.attachmentsToSend(draft))
        do {
            saveNow()
            sent = true
            try await model.sendWithUndo(outgoing, from: account, draft: draft, saved: true)
            dismiss()
        } catch {
            sent = false
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t send. Check your connection and try again."
        }
        sending = false
    }
}


/// "Saved · just now" — always visible while writing.
struct SaveStatus: View {
    let savedAt: Date?
    let blank: Bool
    var failed = false

    var body: some View {
        // Quiet, beside the close button: small grey words, and only the check in green.
        TimelineView(.periodic(from: .now, by: 15)) { context in
            HStack(spacing: 4) {
                if failed {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.trash)
                } else if !blank {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x2E7D46))
                }
                Text(label(now: context.date)).font(.system(size: 12))
                    .foregroundStyle(Palette.ink3)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func label(now: Date) -> String {
        if failed { return "Couldn’t save on this device" }
        if blank { return "" }  // nothing to save yet: show nothing
        guard let savedAt else { return "Saved" }
        let seconds = now.timeIntervalSince(savedAt)
        if seconds < 20 { return "Saved · just now" }
        if seconds < 3600 { return "Saved · \(Int(seconds / 60) == 0 ? 1 : Int(seconds / 60)) min ago" }
        return "Saved · " + savedAt.formatted(date: .omitted, time: .shortened)
    }
}

/// Shown when a draft reopens after the app closed unexpectedly.
struct RecoveredBanner: View {
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle").foregroundStyle(Tone.good.ink).font(.system(size: 18, weight: .medium))
            VStack(alignment: .leading, spacing: 3) {
                Text("Your draft is safe").font(.system(size: 15, weight: .bold))
                Text("Mailbox closed unexpectedly. Everything you typed is here, up to your last word.")
                    .font(.system(size: 13)).foregroundStyle(Tone.good.ink.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Tone.good.ink)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(Tone.good.ink)
        .padding(14)
        .toneBlock(.good)
    }
}

/// Earlier versions of a draft, newest first; tap to restore.
struct DraftVersionsView: View {
    @Environment(\.dismiss) private var dismiss
    let versions: [DraftVersion]
    let restore: (DraftVersion) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(versions.reversed().enumerated()), id: \.offset) { index, v in
                    Button { restore(v) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(index == 0 ? "Latest" : v.savedAt.formatted(date: .omitted, time: .shortened)) · \(v.wordCount) words")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text(v.body.isEmpty ? v.subject : String(v.body.suffix(120)))
                                .font(.system(size: 14)).foregroundStyle(Palette.ink2).lineLimit(2)
                        }
                        .frame(minHeight: 52, alignment: .leading)
                    }
                    .listRowBackground(Palette.paper)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .navigationTitle("Earlier versions")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .sheetSize(nil)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

/// Every saved draft, set like the inbox: centred day bands and one line per draft.
/// Drafts waiting to send later come first, under their own band.
struct DraftsListView: View {
    @Environment(MailboxModel.self) private var model
    var onOpen: (ComposeDraft) -> Void

    private var groups: [(title: String, items: [Draft])] {
        let later = model.drafts.filter { $0.sendAt != nil }.sorted { ($0.sendAt ?? .distantFuture) < ($1.sendAt ?? .distantFuture) }
        var out: [(String, [Draft])] = later.isEmpty ? [] : [("Sending later", later)]
        for d in model.drafts where d.sendAt == nil {
            let t = MailList.bandTitle(d.updatedAt)
            if out.last?.0 == t { out[out.count - 1].1.append(d) } else { out.append((t, [d])) }
        }
        return out.map { (title: $0.0, items: $0.1) }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.items) { d in row(d) }
                } header: {
                    Text(group.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(group.title == "Today" || group.title == "Sending later" ? Palette.ink : Palette.ink2)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .frame(height: 24)
                        .background {
                            Palette.chrome
                                .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                                #if os(macOS)
                                .padding(.horizontal, -24)
                                #endif
                        }
                        .listRowInsets(EdgeInsets())
                        .textCase(nil)
                }
                // The band draws its own lines; the system's line under a section header would double them.
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .listSectionSpacing(0)
        .contentMargins(.top, 0, for: .scrollContent)
        #endif
        .environment(\.defaultMinListRowHeight, 40)
        .environment(\.defaultMinListHeaderHeight, 24)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .overlay {
            if model.drafts.isEmpty {
                Text("No drafts. Anything you start writing is saved here.")
                    .font(.system(size: 15)).foregroundStyle(Palette.ink2)
                    .multilineTextAlignment(.center)
                    .padding(40)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !model.drafts.isEmpty {
                Text("Anything you start writing is saved here. Swipe left to delete.")
                    .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .background(Palette.paper)
        .onAppear { model.loadDrafts() }
    }

    /// Mark · time · to · subject and the start of the text, like an inbox row.
    private func row(_ d: Draft) -> some View {
        let preview = d.body.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
        let subject = d.subject.isEmpty ? "(No subject)" : d.subject
        return Button { onOpen(ComposeDraft(d)) } label: {
            HStack(spacing: 8) {
                Image(systemName: d.sendAt != nil ? "clock" : "pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(d.sendAt != nil ? Palette.blue : Palette.ink3)
                    .frame(width: 16)
                Text(d.sendAt.map { $0.formatted(.dateTime.weekday(.abbreviated).hour()) }
                     ?? d.updatedAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11.5, weight: d.sendAt != nil ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(d.sendAt != nil ? Palette.blue : Palette.ink2)
                    .frame(width: 62, alignment: .leading)
                    .lineLimit(1)
                Text(d.to.isEmpty ? "No one yet" : d.to)
                    .font(.system(size: 13.5))
                    .foregroundStyle(d.to.isEmpty ? Palette.ink3 : Color(hex: 0x2A3335))
                    .frame(width: CompactRow.senderWidth, alignment: .leading)
                    .lineLimit(1)
                Text(preview.isEmpty ? subject : subject + " · " + preview)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color(hex: 0x2A3335))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 0, leading: Metrics.gutter, bottom: 0, trailing: Metrics.gutter))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions {
            Button(role: .destructive) { model.discardDraft(d.id) } label: { Label("Delete", systemImage: "trash") }
            if d.sendAt != nil {
                Button { model.cancelScheduledSend(d.id) } label: { Label("Don’t send", systemImage: "clock.badge.xmark") }
                    .tint(Palette.snoozeInk)
            }
        }
        .contextMenu {
            if d.sendAt != nil {
                Button { model.cancelScheduledSend(d.id) } label: { Label("Cancel Send later", systemImage: "clock.badge.xmark") }
            }
            Button(role: .destructive) { model.discardDraft(d.id) } label: { Label("Delete draft", systemImage: "trash") }
        }
    }
}


/// Send later: four big choices, like the design.
struct SendLaterPicker: View {
    let onPick: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var custom = Date().addingTimeInterval(3600)
    @State private var picking = false

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Send later").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.ink)
                Spacer()
                Text("Premium")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.snoozeInk)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Palette.snoozeTint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            if picking {
                DatePicker("Send at", selection: $custom, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    #if os(iOS)
                    .datePickerStyle(.graphical)
                    #endif
                    .tint(Palette.ink)
                Button { onPick(custom) } label: { Text("Send then") }
                    .buttonStyle(PillButtonStyle(kind: .primary))
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    choice("sun.max", SendLaterOption.tomorrowMorning)
                    choice("circle.lefthalf.filled", SendLaterOption.tomorrowAfternoon)
                    choice("briefcase", SendLaterOption.mondayMorning)
                    Button { withAnimation { picking = true } } label: {
                        tile(symbol: "calendar", title: "Pick date & time", subtitle: "Any time")
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Sent from this device at that time. You can change or cancel it in Drafts.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .padding(.top, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppBackground())
        #if os(macOS)
        .frame(width: 440)
        #endif
    }

    private func choice(_ symbol: String, _ option: SendLaterOption) -> some View {
        let date = option.date()
        return Button { onPick(date) } label: {
            tile(symbol: symbol, title: option.title,
                 subtitle: date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
        }
        .buttonStyle(.plain)
    }

    private func tile(symbol: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(Palette.ink)
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.leading)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(Palette.ink2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
    }
}


/// The earlier email under a reply: folded to one line until you want to see it.
struct QuotedFold: View {
    let text: String
    let isForward: Bool
    @State private var open = false

    private var header: String {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) ?? ""
        return first.hasPrefix("On ") ? first : (isForward ? "Forwarded message" : "Earlier message")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "text.quote").font(.system(size: 13, weight: .semibold))
                    Text(header).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.ink2)
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? "Hide the earlier message" : "Show the earlier message")
            if open {
                ScrollView {
                    Text(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                }
                .frame(maxHeight: 220)
                .transition(.opacity)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairlineStrong))
    }
}


/// To / Cc box: each finished address becomes a chip (× removes it); type the next one at the end.
/// The underlying text stays a plain comma-separated list, so saving and sending are unchanged.
struct RecipientBox: View {
    @Binding var text: String
    /// What's being typed after the chips (kept by the compose window so Send can include it).
    @Binding var typing: String
    var focus: FocusState<ComposeView.Field?>.Binding
    let field: ComposeView.Field
    var placeholder = "Add people"

    private var chips: [EmailAddress] { AddressParser.parseList(text) }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(chips.enumerated()), id: \.offset) { i, a in
                HStack(spacing: 5) {
                    Text(String((a.name.isEmpty ? a.address : a.name).prefix(1)).uppercased())
                        .font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Palette.ink.opacity(0.7), in: Circle())
                    Text(a.address).font(.system(size: 13.5)).foregroundStyle(Palette.ink).lineLimit(1)
                    Button { remove(i) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.ink2)
                            .frame(width: 18, height: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(a.address)")
                }
                .padding(.leading, 4)
                .padding(.trailing, 2)
                .frame(height: 26)
                .background(Palette.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            TextField(chips.isEmpty ? placeholder : "", text: $typing)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.emailAddress)
                #endif
                .focused(focus, equals: field)
                .frame(minWidth: 120, minHeight: 26)
                .onSubmit(commit)
                .onChange(of: typing) { _, v in
                    if v.hasSuffix(",") || v.hasSuffix(" ") || v.hasSuffix(";") { commit() }
                }
                .onChange(of: focus.wrappedValue) { _, f in if f != field { commit() } }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .focusOutline(focus.wrappedValue == field, radius: 6)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = field }
    }

    private func commit() {
        let t = typing.trimmingCharacters(in: CharacterSet(charactersIn: ",; ").union(.whitespacesAndNewlines))
        guard !t.isEmpty else { typing = ""; return }
        text = (chips.map(\.address) + [t]).joined(separator: ", ")
        typing = ""
    }

    private func remove(_ i: Int) {
        var list = chips.map(\.address)
        guard list.indices.contains(i) else { return }
        list.remove(at: i)
        text = list.joined(separator: ", ")
    }
}


/// The send time on an email you're writing: a dashed pill (like a time that isn't real yet).
/// Tap it to change the time; × goes back to sending now.
struct SendTimePill: View {
    let date: Date
    let onChange: () -> Void
    let onClear: () -> Void

    private var label: String {
        let cal = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(date) { return "Sends today, \(time)" }
        if cal.isDateInTomorrow(date) { return "Sends tomorrow, \(time)" }
        return "Sends " + date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) + ", \(time)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onChange) {
                HStack(spacing: 8) {
                    Image(systemName: "clock.fill").font(.system(size: 15))
                    Text(label).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label). Change the time")
            Spacer(minLength: 8)
            Button(action: onClear) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Send now instead")
            .accessibilityLabel("Don’t schedule, send now instead")
        }
        .foregroundStyle(Palette.blue)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 40)
        .background(Palette.blue.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.blue.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }
}
