import SwiftUI
import MailboxCore

struct OnboardingView: View {
    @State private var showAdd = false
    @State private var showPrivacy = false

    var body: some View {
        ZStack {
            Palette.chrome.ignoresSafeArea()
            // Soft warm glow, echoing the app icon.
            Circle()
                .fill(Palette.hot)
                .frame(width: 420, height: 420)
                .blur(radius: 120)
                .opacity(0.28)
                .offset(x: 140, y: -260)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                AppMark(size: 64)
                    .padding(.top, 24)
                Spacer()
                Eyebrow(text: "Private · Spam-free · Calm")
                    .padding(.bottom, 14)
                (Text("Email that\nsorts itself.\n").foregroundStyle(Palette.ink)
                 + Text("Finally.").foregroundStyle(Palette.ink3))
                    .font(.system(size: 44, weight: .bold))
                    .tracking(-1.2)
                    .lineSpacing(-4)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Spam stays out, important mail floats up, and anything can wait until later with one swipe.")
                    .font(.system(.body))
                    .foregroundStyle(Palette.ink2)
                    .padding(.top, 16)
                    .frame(maxWidth: 420, alignment: .leading)
                VStack(alignment: .leading, spacing: 14) {
                    feature("tray.2.fill", Palette.list, "Newsletters and promotions kept out of your Inbox")
                    feature("creditcard.fill", Palette.color(for: .alert), "Bank, security and account alerts always get through")
                    feature("clock.fill", Palette.snooze, "Snooze anything until the right time")
                }
                .padding(.vertical, 28)
                Button("Add your email") { showAdd = true }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                Button("Gmail, iCloud, Yahoo, Fastmail & more") { showAdd = true }
                    .font(.system(.footnote, weight: .medium))
                    .foregroundStyle(Palette.ink2)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.plain)
                Button("How Mailbox handles your privacy") { showPrivacy = true }
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.ink3)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .frame(maxWidth: 560)
        }
        .sheet(isPresented: $showAdd) { AddAccountView() }
        .sheet(isPresented: $showPrivacy) { NavigationStack { PrivacyView() } }
    }

    private func feature(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.12), in: Circle())
            Text(text).font(.system(.subheadline, weight: .medium)).foregroundStyle(Palette.ink)
        }
    }
}

struct AddAccountView: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var provider: MailProvider = .gmail
    @State private var email = ""
    @State private var name = ""
    @State private var password = ""
    @State private var imapHost = ""
    @State private var imapPort = "993"
    @State private var smtpHost = ""
    @State private var smtpPort = "465"
    @State private var smtpStartTLS = false
    @State private var working = false
    @State private var problem: String?

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(text: "Step 1")
                        DisplayTitle(text: "Who’s your email with?", size: 28)
                    }
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(MailProvider.allCases) { p in
                            Button { provider = p } label: {
                                Text(p.title)
                                    .font(.system(.subheadline, weight: .semibold))
                                    .foregroundStyle(provider == p ? Palette.cream : Palette.ink)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .background(provider == p ? Palette.ink : Palette.paper,
                                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(provider == p ? .clear : Palette.hairline))
                                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(provider == p ? .isSelected : [])
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Eyebrow(text: "Step 2")
                        DisplayTitle(text: "Sign in", size: 28)
                        InputField(title: "Your name (shown when you send)", text: $name, kind: .name)
                        InputField(title: "Email address", text: $email, kind: .email)
                            .onChange(of: email) { _, newValue in
                                let guess = MailProvider.detect(email: newValue)
                                if guess != .other { provider = guess }
                            }
                        InputField(title: "App password", text: $password, kind: .secret)
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("What’s an app password?", systemImage: "key.fill")
                                .font(.system(.subheadline, weight: .bold))
                                .foregroundStyle(Palette.ink)
                            Text("It’s a separate password just for Mailbox, so your real password is never shared. You can revoke it anytime.")
                                .font(.system(.subheadline)).foregroundStyle(Palette.ink2)
                            Text(provider.appPasswordHelp)
                                .font(.system(.subheadline)).foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if let url = provider.appPasswordURL {
                                Button { openURL(url) } label: {
                                    Label("Create one for \(provider.title)", systemImage: "arrow.up.right.square")
                                }
                                .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: false))
                            }
                        }
                    }

                    if provider == .other {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(text: "Server details")
                            InputField(title: "Incoming (IMAP) server, e.g. imap.example.com", text: $imapHost, kind: .host)
                            InputField(title: "IMAP port", text: $imapPort, kind: .number)
                            InputField(title: "Outgoing (SMTP) server, e.g. smtp.example.com", text: $smtpHost, kind: .host)
                            InputField(title: "SMTP port", text: $smtpPort, kind: .number)
                            Toggle("Outgoing server uses STARTTLS (usually port 587)", isOn: $smtpStartTLS)
                                .tint(Palette.blue)
                                .frame(minHeight: 44)
                        }
                    }

                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(.subheadline, weight: .medium))
                            .foregroundStyle(Palette.trash)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button { Task { await connect() } } label: {
                        if working {
                            HStack(spacing: 10) { ProgressView().tint(Palette.cream); Text("Connecting…") }
                        } else {
                            Text("Connect")
                        }
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .disabled(working || email.isEmpty || password.isEmpty)
                    .opacity(email.isEmpty || password.isEmpty ? 0.5 : 1)

                    Text("Your app password is stored in your device’s secure Keychain and is only ever sent to your email provider.")
                        .font(.system(.footnote)).foregroundStyle(Palette.ink3)
                }
                .padding(Metrics.gutter)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.chrome)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
        #endif
    }

    private func connect() async {
        working = true
        problem = nil
        var imap: ServerSettings?
        var smtp: ServerSettings?
        if provider == .other {
            guard !imapHost.isEmpty, !smtpHost.isEmpty else {
                problem = "Please fill in both server names."
                working = false
                return
            }
            imap = ServerSettings(host: imapHost.trimmingCharacters(in: .whitespaces), port: Int(imapPort) ?? 993, security: .tls)
            smtp = ServerSettings(host: smtpHost.trimmingCharacters(in: .whitespaces), port: Int(smtpPort) ?? 465,
                                  security: smtpStartTLS ? .startTLS : .tls)
        }
        do {
            try await model.addAccount(email: email, password: password, provider: provider, displayName: name, imap: imap, smtp: smtp)
            dismiss()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t connect. Check your details and try again."
        }
        working = false
    }
}

struct InputField: View {
    enum Kind { case name, email, secret, host, number }
    let title: String
    @Binding var text: String
    let kind: Kind

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(.footnote, weight: .semibold)).foregroundStyle(Palette.ink2)
            Group {
                if kind == .secret {
                    SecureField("", text: $text)
                } else {
                    TextField("", text: $text)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(.body))
            .foregroundStyle(Palette.ink)
            #if os(iOS)
            .keyboardType(kind == .email ? .emailAddress : kind == .number ? .numberPad : kind == .host ? .URL : .default)
            .textInputAutocapitalization(kind == .name ? .words : .never)
            .textContentType(kind == .email ? .emailAddress : kind == .secret ? .password : kind == .name ? .name : nil)
            #endif
            .autocorrectionDisabled(kind != .name)
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline))
        }
    }
}

struct SettingsView: View {
    @Environment(MailboxModel.self) private var model
    @State private var showAdd = false
    @State private var confirmRemove: MailAccount?

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                section("Accounts") {
                    ForEach(model.accounts) { account in
                        HStack(spacing: 14) {
                            Avatar(address: EmailAddress(name: account.displayName, address: account.email), size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.email).font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(account.provider.title).font(.system(.footnote)).foregroundStyle(Palette.ink2)
                            }
                            Spacer()
                            Button("Remove") { confirmRemove = account }
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(Palette.trash)
                                .frame(minWidth: 44, minHeight: 44)
                                .buttonStyle(.plain)
                        }
                    }
                    Button { showAdd = true } label: { Label("Add another account", systemImage: "plus") }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                }

                section("Smart sorting") {
                    Toggle(isOn: $model.smartSorting) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Smart sorting & summaries").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Double-checks uncertain spam, adds one-line summaries and suggests quick replies. Sends the sender, subject and a short preview of new emails to Mailbox’s server. Turn off to keep everything on this device.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.blue)
                }

                section("Filtering") {
                    Toggle(isOn: $model.tidyServer) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Tidy my inbox everywhere").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Files Noise into a “Noise” folder (a label on Gmail) and spam into Spam on your mail server, so the web and your other apps stay clean too. Nothing is deleted.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.blue)
                }

                ruleSection("Always in Inbox", senders: model.inboxSenders, empty: "Senders you say yes to appear here.")
                ruleSection("Always in Noise", senders: model.noiseSenders, empty: "Senders you send to Noise or unsubscribe from appear here.")
                ruleSection("Blocked", senders: model.blockedSenders, empty: "No one yet. Blocked senders go straight to Spam.")

                #if os(macOS)
                section("Mac") { LaunchAtLoginToggle() }
                #endif

                section("About") {
                    NavigationLink { PrivacyView() } label: {
                        HStack {
                            Label("Privacy", systemImage: "hand.raised.fill").foregroundStyle(Palette.ink)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let last = model.lastSync {
                        Text("Last checked \(last.formatted(date: .omitted, time: .shortened))")
                            .font(.system(.footnote)).foregroundStyle(Palette.ink3)
                    }
                    Text("Mailbox 1.0").font(.system(.footnote)).foregroundStyle(Palette.ink3)
                }
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.chrome)
        .navigationTitle("Settings")
        .sheet(isPresented: $showAdd) { AddAccountView() }
        .confirmationDialog("Remove this account from Mailbox?", isPresented: Binding(
            get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let a = confirmRemove { model.removeAccount(a) }
                confirmRemove = nil
            }
        } message: {
            Text("Your email stays safe with your provider. Mailbox just stops showing it here.")
        }
    }

    private func ruleSection(_ title: String, senders: [String], empty: String) -> some View {
        section(title) {
            if senders.isEmpty {
                Text(empty).font(.system(.subheadline)).foregroundStyle(Palette.ink2)
            } else {
                ForEach(senders, id: \.self) { sender in
                    HStack {
                        Text(sender).font(.system(.subheadline)).foregroundStyle(Palette.ink).lineLimit(1)
                        Spacer()
                        Button("Remove") { model.clearRule(for: sender) }
                            .font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(Palette.blue)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Eyebrow(text: title)
            Card { VStack(alignment: .leading, spacing: 14) { content() } }
        }
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Eyebrow(text: "Privacy, in plain English")
                DisplayTitle(text: "Your email stays yours.", size: 30)
                item("Your password", "Mailbox uses an app password that you create. It’s stored in your device’s secure Keychain and only ever sent to your email provider (like Google or Apple) to sign in.")
                item("Your email", "Mailbox connects straight from your device to your email provider. Your messages are stored on your device so the app is fast — never on our servers.")
                item("Filtering", "The filter that decides between Inbox, Noise and Spam runs on your device, and learns on your device from your choices. If “Tidy my inbox everywhere” is on, Mailbox moves Noise and Spam into folders in your own email account so other apps stay clean — nothing is deleted.")
                item("Drafts", "What you write is saved on your device as you type, and a copy is kept in the Drafts folder of your own email account so you can finish it anywhere. Drafts are never sent to our servers.")
                item("Unsubscribing", "When you tap Unsubscribe, Mailbox uses the sender’s own unsubscribe link or address, sent from your device. Some senders ask you to confirm on their website.")
                item("Smart sorting (optional)", "If Smart sorting is on, the sender, subject and a short preview (up to about 600 characters) of new emails — plus the text of an email you open, for quick replies, and the words you type into search (never the emails themselves) — are sent securely to Mailbox’s server to double-check spam, write one-line summaries and suggest replies. This text is processed to give you an answer and isn’t stored by Mailbox or used for advertising. Turn it off any time in Settings and nothing leaves your device except the connection to your email provider.")
                item("Tracking", "Emails are shown as plain text by default so senders can’t see when you open them. Images and the original design load only if you ask.")
                item("Notifications", "Only for important emails, bank, security and account alerts, and snoozed emails coming back — and only if you allow it. Mailbox checks for new mail in the background on your device; nothing is sent to us to do this.")
                item("No ads, no selling", "We don’t sell or share your data, and there’s no advertising in Mailbox.")
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.chrome)
        .navigationTitle("Privacy")
    }

    private func item(_ title: String, _ text: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(.headline)).foregroundStyle(Palette.ink)
                Text(text).font(.system(.subheadline)).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
