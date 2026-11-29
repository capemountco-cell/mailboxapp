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
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "Snooze", color: Palette.snoozeInk)
                    DisplayTitle(text: "Bring it back…", size: 28)
                    Text(message.subject).font(.system(.subheadline)).foregroundStyle(Palette.ink2).lineLimit(1)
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
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(Palette.snooze)
                                Text(option.title).font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(Formatters.wake(date)).font(.system(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline))
                            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Button { withAnimation { showCustom.toggle() } } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "calendar.badge.clock").font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.blue)
                            Text("Pick a date").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Choose exactly when").font(.system(.caption)).foregroundStyle(Palette.ink2)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline))
                        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if showCustom {
                    Card {
                        VStack(spacing: 14) {
                            DatePicker("Bring back on", selection: $customDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                                .datePickerStyle(.graphical)
                                .tint(Palette.snooze)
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
        }
        .background(Palette.chrome)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Palette.snooze)
            DisplayTitle(text: "Want a nudge?", size: 28)
            Text("Mailbox can tell you when an important email or a bank, security or account alert arrives, and when a snoozed email comes back. Newsletters and promotions never notify you.")
                .font(.system(.body)).foregroundStyle(Palette.ink2)
            Button("Yes, notify me") { model.answerNotificationPrimer(allow: true) }
                .buttonStyle(PillButtonStyle(kind: .hot))
            Button("Not now") { model.answerNotificationPrimer(allow: false) }
                .buttonStyle(PillButtonStyle(kind: .secondary))
        }
        .padding(28)
        .background(Palette.chrome)
        .presentationDetents([.medium])
        #if os(macOS)
        .frame(width: 420)
        #endif
    }
}

// MARK: - Compose

struct ComposeDraft: Identifiable {
    let id = UUID()
    var to = ""
    var cc = ""
    var subject = ""
    var body = ""
    var inReplyTo: String?
    var references: [String] = []
    var accountID: String?

    static func forward(_ m: MailMessage, body: String) -> ComposeDraft {
        var d = ComposeDraft()
        d.subject = MessageComposer.forwardSubject(m.subject)
        let header = "\n\n---------- Forwarded message ----------\nFrom: \(m.from.displayName) <\(m.from.address)>\nDate: \(m.date.formatted(date: .abbreviated, time: .shortened))\nSubject: \(m.subject)\n\n"
        d.body = header + body
        d.accountID = m.accountID
        return d
    }

    static func reply(to m: MailMessage, quick: String?, quoted: String) -> ComposeDraft {
        var d = ComposeDraft()
        d.to = (m.replyTo ?? m.from).address
        d.subject = MessageComposer.replySubject(m.subject)
        d.body = (quick ?? "") + MessageComposer.quoted(quoted, from: m.from, date: m.date)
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
    @State private var showCc = false
    @State private var sending = false
    @State private var problem: String?
    @FocusState private var focus: Field?

    enum Field { case to, cc, subject, body }

    private var account: MailAccount? {
        model.accounts.first { $0.id == draft.accountID } ?? model.accounts.first
    }

    private var recipients: [EmailAddress] { AddressParser.parseList(draft.to) }
    private var canSend: Bool {
        !recipients.isEmpty && recipients.allSatisfy { $0.address.contains("@") && $0.address.contains(".") } && !sending
    }

    var body: some View {
        NavigationStack {
            ScrollView {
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
                    TextEditor(text: $draft.body)
                        .font(.system(size: 17))
                        .lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(Palette.ink)
                        .frame(minHeight: 320)
                        .padding(.top, 12)
                        .focused($focus, equals: .body)
                    if let problem {
                        Text(problem)
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(Palette.trash)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, Metrics.gutter)
            }
            .background(Palette.paper)
            .navigationTitle(draft.inReplyTo == nil ? "New Email" : "Reply")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await send() } } label: {
                        if sending { ProgressView() } else { Text("Send").bold() }
                    }
                    .disabled(!canSend)
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .onAppear { focus = draft.to.isEmpty ? .to : .body }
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
            to: recipients, cc: AddressParser.parseList(draft.cc), subject: draft.subject, body: draft.body,
            inReplyTo: draft.inReplyTo, references: draft.references)
        do {
            try await model.send(outgoing, from: account)
            dismiss()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t send. Check your connection and try again."
        }
        sending = false
    }
}
