import SwiftUI
import MailboxCore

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
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "bell")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text("Want a nudge?")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Palette.ink)
            Text("Mailbox can tell you when an important email or a bank, security or account alert arrives, and when a snoozed email comes back. Newsletters and promotions never notify you.")
                .font(.system(.body)).foregroundStyle(Palette.ink2)
            Button("Yes, notify me") { model.answerNotificationPrimer(allow: true) }
                .buttonStyle(PillButtonStyle(kind: .primary))
            Button("Not now") { model.answerNotificationPrimer(allow: false) }
                .buttonStyle(PillButtonStyle(kind: .secondary))
        }
        .padding(28)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppBackground())
        .sheetSize(440)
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
    var subject = ""
    /// What you write.
    var body = ""
    /// The earlier email being replied to or forwarded. Kept out of the typing area
    /// (shown folded underneath) and added below your text when it's sent or saved.
    var quoted = ""
    var inReplyTo: String?
    var references: [String] = []
    var accountID: String?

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
        subject = d.subject
        let parts = ComposeDraft.split(d.body)
        body = parts.body
        quoted = parts.quoted
        inReplyTo = d.inReplyTo
        references = d.references
        accountID = d.accountID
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
    @Environment(\.dismiss) private var dismiss
    @State var draft: ComposeDraft
    @AppStorage("sendLaterEnabled") private var sendLaterEnabled = false
    @State private var showSendLater = false
    @State private var showCc = false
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

    enum Field { case to, cc, subject, body }

    /// Saves to the device on every change (a few kilobytes, instant), so nothing is ever lost.
    private func saveNow() {
        guard !sent else { return }
        if let saved = model.saveDraft(draft) {
            savedAt = saved.updatedAt
            versions = saved.versions
        }
    }

    private var account: MailAccount? {
        model.accounts.first { $0.id == draft.accountID } ?? model.shownAccount ?? model.accounts.first
    }

    private var recipients: [EmailAddress] { AddressParser.parseList(draft.to) }
    private var canSend: Bool {
        !recipients.isEmpty && recipients.allSatisfy { $0.address.contains("@") && $0.address.contains(".") } && !sending
    }

    var body: some View {
        NavigationStack {
                VStack(alignment: .leading, spacing: 0) {
                    if model.accounts.count > 1 {
                        Picker("From", selection: Binding(get: { account?.id ?? "" }, set: { draft.accountID = $0 })) {
                            ForEach(model.accounts) { Text($0.email).tag($0.id) }
                        }
                        .padding(.vertical, 10)
                        Divider().overlay(Palette.hairline)
                    }
                    field("To", text: $draft.to, field: .to, email: true) {
                        Button(showCc ? "Hide Cc" : "Cc") { withAnimation { showCc.toggle() } }
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(Palette.blue)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.plain)
                    }
                    if showCc { field("Cc", text: $draft.cc, field: .cc, email: true) { EmptyView() } }
                    field("Subject", text: $draft.subject, field: .subject, email: false) { EmptyView() }
                    // The typing area fills the space and scrolls by itself, so the To / Subject lines stay put.
                    TextEditor(text: $draft.body)
                        .font(.system(size: 17))
                        .lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(Palette.ink)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 8)
                        .padding(.horizontal, -5) // line the text up with the labels above
                        .focused($focus, equals: .body)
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
                .padding(.horizontal, Metrics.gutter)
            .background(AppBackground())
            .navigationTitle(draft.inReplyTo == nil ? "New Email" : "Reply")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Closing keeps the draft. Only sending (or Delete draft) removes it.
                    Button("Close") { saveNow(); dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    SaveStatus(savedAt: savedAt, blank: draft.to.isEmpty && draft.subject.isEmpty && draft.body.isEmpty)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if sendLaterEnabled && model.isPremium {
                            Button { showSendLater = true } label: { Label("Send later…", systemImage: "clock.badge") }
                                .disabled(!canSend)
                        }
                        Button { showVersions = true } label: { Label("Earlier versions", systemImage: "clock.arrow.circlepath") }
                            .disabled(versions.count < 2)
                        Button(role: .destructive) { confirmDiscard = true } label: { Label("Delete draft", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Draft options")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await send() } } label: {
                        if sending { ProgressView() } else { Text("Send").bold() }
                    }
                    .disabled(!canSend)
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .onAppear {
                focus = draft.to.isEmpty ? .to : .body
                model.openedDraft(draft.id)
                showRecoveredBanner = draft.recovered
                saveNow()
            }
            .onChange(of: draft.to) { _, _ in saveNow() }
            .onChange(of: draft.cc) { _, _ in saveNow() }
            .onChange(of: draft.subject) { _, _ in saveNow() }
            .onChange(of: draft.body) { _, _ in saveNow() }
            .onChange(of: scenePhase) { _, phase in
                // Leaving the app (or the screen locking): save and copy to the Drafts folder right away.
                if phase != .active { saveNow(); model.syncDraftSoon(draft.id, immediately: true) }
            }
            .onDisappear {
                if !sent { saveNow(); model.closedDraft(draft.id) }
            }
            .overlay(alignment: .top) {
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
                showSendLater = false
                model.scheduleSend(draft, at: date)
                dismiss()
            }
            .sheetSize(520)
            .dismissOnOutsideClick()
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }

    @ViewBuilder
    private func field<Trailing: View>(_ label: String, text: Binding<String>, field: Field, email: Bool,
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

    private func send() async {
        guard let account else { problem = "Add an email account first."; return }
        sending = true
        problem = nil
        let outgoing = OutgoingMessage(
            from: EmailAddress(name: account.displayName == account.email ? "" : account.displayName, address: account.email),
            to: recipients, cc: AddressParser.parseList(draft.cc), subject: draft.subject, body: draft.fullBody,
            inReplyTo: draft.inReplyTo, references: draft.references)
        do {
            saveNow()
            try await model.send(outgoing, from: account)
            sent = true
            model.sentDraft(draft.id)
            dismiss()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t send. Check your connection and try again."
        }
        sending = false
    }
}


/// "Saved · just now" — always visible while writing.
struct SaveStatus: View {
    let savedAt: Date?
    let blank: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            HStack(spacing: 5) {
                Image(systemName: blank ? "pencil" : "checkmark").font(.system(size: 11, weight: .bold))
                Text(label(now: context.date)).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(blank ? Palette.ink2 : Color(hex: 0x1F6B3B))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(blank ? Palette.sunk : Color(hex: 0xE3F0E6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    private func label(now: Date) -> String {
        if blank { return "New email" }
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
            Image(systemName: "checkmark.shield.fill").foregroundStyle(Color(hex: 0x7FD69A)).font(.system(size: 18))
            VStack(alignment: .leading, spacing: 3) {
                Text("Your draft is safe").font(.system(size: 15, weight: .bold))
                Text("Mailbox closed unexpectedly. Everything you typed is here, up to your last word.")
                    .font(.system(size: 13)).foregroundStyle(Color(hex: 0xCFC5B5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: 0xCFC5B5))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(Palette.cream)
        .padding(14)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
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

/// Every saved draft, newest first.
struct DraftsListView: View {
    @Environment(MailboxModel.self) private var model
    var onOpen: (ComposeDraft) -> Void

    var body: some View {
        List {
            if model.drafts.isEmpty {
                Text("No drafts. Anything you start writing is saved here automatically.")
                    .font(.system(size: 15)).foregroundStyle(Palette.ink2)
                    .listRowBackground(Palette.paper)
            }
            ForEach(model.drafts) { d in
                Button { onOpen(ComposeDraft(d)) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(d.subject.isEmpty ? "(No subject)" : d.subject)
                                .font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink).lineLimit(1)
                            Spacer()
                            if let at = d.sendAt {
                                Label("Sends " + at.formatted(.dateTime.weekday(.abbreviated).hour().minute()), systemImage: "clock")
                                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.snoozeInk)
                            } else {
                                Text(Formatters.shortDate(d.updatedAt)).font(.system(size: 13)).foregroundStyle(Palette.ink2)
                            }
                        }
                        if !d.to.isEmpty { Text("To \(d.to)").font(.system(size: 14)).foregroundStyle(Palette.ink2).lineLimit(1) }
                        Text(d.body.split(whereSeparator: { $0.isNewline }).joined(separator: " "))
                            .font(.system(size: 14)).foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                    .frame(minHeight: 64, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Palette.paper)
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
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .onAppear { model.loadDrafts() }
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
