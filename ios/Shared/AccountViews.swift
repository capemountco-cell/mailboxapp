import AuthenticationServices
import SwiftUI
import MailboxCore
#if os(macOS)
import CoreImage.CIFilterBuiltins
#endif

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
                (Text("Your inbox,\nsorted before\n").foregroundStyle(Palette.ink)
                 + Text("you open it.").foregroundStyle(Palette.ink3))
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
        .sheet(isPresented: $showAdd) { AddAccountView().dismissOnOutsideClick() }
        .sheet(isPresented: $showPrivacy) { NavigationStack { PrivacyView() }.dismissOnOutsideClick() }
    }

    private func feature(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 14) {
            AppSymbol(symbol: symbol, size: 15, weight: .bold)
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
    @State private var password = ""
    @State private var imapHost = ""
    @State private var imapPort = "993"
    @State private var smtpHost = ""
    @State private var smtpPort = "465"
    @State private var smtpStartTLS = false
    @State private var working = false
    @State private var problem: String?
    @State private var showHelp = false
    @State private var google = GoogleSignInFlow()
    /// Step 1: your email. Step 2: paste the code (or password and servers).
    @State private var step = 1

    private var check: AppPasswordCheck { provider.checkAppPassword(password) }
    private var canConnect: Bool {
        email.contains("@") && !working && check != .empty
    }
    private var codeURL: URL? { provider.appPasswordSteps.last.flatMap { provider.url(for: $0, email: email) } }
    private var detected: MailProvider { MailProvider.detect(email: email) }
    /// Gmail on a Mac: step 2 offers the iPhone first instead of opening the browser.
    private var macGmail: Bool {
        #if os(macOS)
        return provider == .gmail
        #else
        return false
        #endif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Step \(step) of 2")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink2)
                        .padding(.bottom, 8)
                    if step == 1 { stepOne } else { stepTwo }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .onAppear {
                    // Opened from "added on your other device": start with that address filled in.
                    if let p = model.addAccountPrefill {
                        email = p.email
                        provider = p.provider
                        model.addAccountPrefill = nil
                    }
                }
                .animation(.easeOut(duration: 0.22), value: step)
            }
            .background(Palette.chrome)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .sheet(isPresented: $showHelp) {
                CodeHelpSheet(provider: provider, email: email) { url in openURL(url) }
                    .sheetSize(nil)
                    .dismissOnOutsideClick()
            }
        }
        #if os(macOS)
        .frame(width: 500, height: (provider == .other && step == 2) || (provider == .gmail && step == 1) ? 640 : 460)
        #endif
    }

    /// Step 1 — just your email, then one button that opens the provider's code page and moves on.
    @ViewBuilder private var stepOne: some View {
        Text(provider == .other ? "Connect your email" : "Connect \(provider.title)")
            .font(.system(size: 30, weight: .bold))
            .tracking(-0.7)
            .foregroundStyle(Palette.ink)
        promise.padding(.top, 10)

        InputField(title: "Email", text: $email, kind: .email)
            .padding(.top, 28)
            .onChange(of: email) { _, newValue in
                let guess = MailProvider.detect(email: newValue)
                if guess != .other { provider = guess }
            }
            .onSubmit { goToStepTwo() }

        if email.contains("@"), detected == .other {
            providerPicker.padding(.top, 12)
        }

        if provider == .gmail && GoogleSignInFlow.isConfigured {
            Button { Task { await signInWithGoogle() } } label: {
                HStack(spacing: 10) {
                    if working { ProgressView().tint(Palette.cream) }
                    Text(working ? "Signing in…" : "Sign in with Google")
                }
            }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .disabled(working)
            .padding(.top, 24)
            Text("Easiest: Google’s own sign-in page. No code to copy.")
                .font(.system(size: 13)).foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 8)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundStyle(Palette.trash)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            HStack(spacing: 10) {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                Text("or use a code").font(.system(size: 13)).foregroundStyle(Palette.ink2).fixedSize()
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            .padding(.top, 22)
        }

        if provider == .gmail, let twoStep = provider.appPasswordSteps.first.flatMap({ provider.url(for: $0, email: email) }) {
            // Google only makes codes once 2-Step Verification is on: the usual cause of "not available".
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("1").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink)
                        .frame(width: 22, height: 22).background(Color.white, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.hairlineStrong))
                    Text("Turn on 2-Step Verification").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                }
                Text("Google only makes codes once it’s on. Already on? Skip to step 2.")
                    .font(.system(size: 14)).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button { openURL(twoStep) } label: {
                    HStack(spacing: 8) {
                        Text("Check 2-Step Verification")
                        Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .bold))
                    }
                }
                .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: false))
                .disabled(!email.contains("@"))
                .opacity(email.contains("@") ? 1 : 0.4)
            }
            .padding(14)
            .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))
            .padding(.top, 20)
            HStack(spacing: 8) {
                Text("2").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink)
                    .frame(width: 22, height: 22).background(Color.white, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.hairlineStrong))
                Text("Get your code").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            .padding(.top, 18)
            // Google often asks for a passkey first, which a Mac may not have.
            Text("If Google asks for a passkey this device can’t use, choose Try another way, or scan the code with your iPhone. You don’t need to create a new passkey.")
                .font(.system(size: 13)).foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }

        Button { goToStepTwo() } label: {
            HStack(spacing: 10) {
                if codeURL != nil && !macGmail {
                    Text("Get code from \(provider.companyName)")
                    Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .bold))
                } else {
                    Text("Continue")
                }
            }
        }
        .buttonStyle(PillButtonStyle(kind: .primary))
        .disabled(!email.contains("@"))
        .opacity(email.contains("@") ? 1 : 0.4)
        .padding(.top, 24)
    }

    /// Step 2 — paste the code. The email sits on top with "Change" to go back.
    @ViewBuilder private var stepTwo: some View {
        // Who you're connecting, with Change to go back.
        HStack(spacing: 10) {
            Text(String(provider.companyName.prefix(1)))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Palette.ink2)
                .frame(width: 36, height: 36)
                .background(Color.white, in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline))
            VStack(alignment: .leading, spacing: 1) {
                Text("Connecting").font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                Text(email).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Change") { step = 1; problem = nil }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.ink2)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityLabel("Change email, currently \(email)")
        }

        Text(provider == .other ? "Sign in" : "Paste your code")
            .font(.system(size: 30, weight: .bold))
            .tracking(-0.7)
            .foregroundStyle(Palette.ink)
            .padding(.top, 20)
        Text(provider == .other
             ? "Your password, and your provider’s server names."
             : provider.appPasswordShape != nil
               ? "Copy the 16-letter code from \(provider.companyName)’s page. It lets Mailbox read your mail without your password."
               : "Copy the code on \(provider.companyName)’s page and paste it below.")
            .font(.system(size: 16))
            .foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)

        #if os(macOS)
        // On a Mac, Google often asks for the passkey on your iPhone, so offer the phone first.
        if provider == .gmail, let codeURL { PhoneQRCard(url: codeURL, company: provider.companyName).padding(.top, 20) }
        #endif

        codeField.padding(.top, 22)

        if provider == .other { serverFields.padding(.top, 20) }

        if let problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(Palette.trash)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }

        Button { Task { await connect() } } label: {
            if working {
                HStack(spacing: 10) { ProgressView().tint(Palette.cream); Text("Connecting…") }
            } else {
                Text("Connect")
            }
        }
        .buttonStyle(PillButtonStyle(kind: .primary))
        .disabled(!canConnect)
        .opacity(canConnect || working ? 1 : 0.4)
        .padding(.top, 24)

        if provider != .other {
            Label("Kept only in this device’s Keychain", systemImage: "lock")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }

        // Quiet help rows instead of a warning box.
        VStack(spacing: 0) {
            if provider == .gmail {
                helpRow(icon: "questionmark.circle", title: "Google said “not available”?",
                        detail: "Turn on 2-Step Verification first. It takes a minute.") { showHelp = true }
            } else if !provider.appPasswordSteps.isEmpty {
                helpRow(icon: "questionmark.circle", title: "Need help?", detail: nil) { showHelp = true }
            }
            if let codeURL {
                if provider != .other { Divider().overlay(Palette.hairline) }
                helpRow(icon: "arrow.up.right.square", title: "Open \(provider.companyName)’s page again", detail: nil) {
                    openURL(codeURL)
                }
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .padding(.top, 28)
    }

    private func helpRow(icon: String, title: String, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Palette.ink2).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                    if let detail { Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.ink2) }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink3)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func signInWithGoogle() async {
        working = true
        problem = nil
        defer { working = false }
        do {
            let result = try await google.signIn(hint: email.contains("@") ? email : nil)
            email = result.email
            try await model.addAccount(email: result.email, password: result.credential, provider: .gmail,
                                       displayName: nameFromEmail)
            dismiss()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Closed the sign-in sheet: nothing to say.
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t sign in with Google. Please try again."
        }
    }

    private func goToStepTwo() {
        guard email.contains("@") else { return }
        #if os(macOS)
        // Gmail on a Mac: show the phone option first (Google's passkey usually lives there).
        if let codeURL, provider != .gmail { openURL(codeURL) }
        #else
        if let codeURL { openURL(codeURL) }
        #endif
        step = 2
    }

    private var promise: some View {
        Group {
            if provider == .other {
                Text("Use an app password if your provider offers one.")
                    .foregroundStyle(Palette.ink2)
            } else {
                (Text("Mailbox uses a code from \(provider.companyName) — ").foregroundStyle(Palette.ink2)
                 + Text("never your \(provider.passwordOwnerName) password.").fontWeight(.semibold).foregroundStyle(Palette.ink))
            }
        }
        .font(.system(size: 17))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var providerPicker: some View {
        Menu {
            ForEach(MailProvider.allCases) { p in
                Button(p.title) { provider = p }
            }
        } label: {
            HStack(spacing: 6) {
                Text("Email provider: \(provider.title)")
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Palette.ink)
            .frame(minHeight: 44)
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        #endif
        .fixedSize()
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(provider == .other ? "Password" : "Your code")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.ink2)
            SecureOrPlainCodeField(code: $password,
                                   monospaced: provider.appPasswordShape != nil,
                                   placeholder: provider.appPasswordShape != nil ? "xxxx xxxx xxxx xxxx" : "",
                                   border: borderColor)
            HStack(spacing: 8) {
                codeStatus
                Spacer(minLength: 8)
                #if os(iOS)
                // Pasting avoids mistyping look-alike letters (l and i, I and l).
                PasteButton(payloadType: String.self) { strings in
                    if let s = strings.first { password = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                .labelStyle(.titleOnly)
                .buttonBorderShape(.capsule)
                .tint(Palette.ink)
                #else
                Button("Paste") {
                    if let s = NSPasteboard.general.string(forType: .string) {
                        password = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: false))
                .fixedSize()
                #endif
            }

        }
    }

    private var borderColor: Color {
        switch check {
        case .looksRight: return Palette.archive
        default: return Palette.hairlineStrong
        }
    }

    @ViewBuilder private var codeStatus: some View {
        switch check {
        case .looksRight:
            Label("Looks right", systemImage: "checkmark")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(hex: 0x1F6B3B))
        default:
            EmptyView()
        }
    }

    private var serverFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            InputField(title: "Incoming (IMAP) server, e.g. imap.example.com", text: $imapHost, kind: .host)
            InputField(title: "IMAP port", text: $imapPort, kind: .number)
            InputField(title: "Outgoing (SMTP) server, e.g. smtp.example.com", text: $smtpHost, kind: .host)
            InputField(title: "SMTP port", text: $smtpPort, kind: .number)
            Toggle("Outgoing server uses STARTTLS (usually port 587)", isOn: $smtpStartTLS)
                .tint(Palette.blue)
                .frame(minHeight: 44)
        }
    }

    /// "jordan.reyes@gmail.com" → "Jordan Reyes". Changeable later.
    private var nameFromEmail: String {
        let local = email.split(separator: "@").first.map(String.init) ?? ""
        let words = local.split(whereSeparator: { ".-_".contains($0) || $0.isNumber }).map { $0.capitalized }
        return words.isEmpty ? email : words.joined(separator: " ")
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
            try await model.addAccount(email: email, password: provider.normalizedAppPassword(password), provider: provider,
                                       displayName: nameFromEmail, imap: imap, smtp: smtp)
            dismiss()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn’t connect. Check your details and try again."
        }
        working = false
    }
}

/// The code field: codes are shown as you paste them (they aren't your password); a real password stays hidden.
struct SecureOrPlainCodeField: View {
    @Binding var code: String
    var monospaced: Bool
    var placeholder: String
    var border: Color

    var body: some View {
        Group {
            if monospaced {
                TextField(placeholder, text: $code)
                    .font(.system(size: 18, design: .monospaced))
            } else {
                SecureField("", text: $code).font(.system(.body))
            }
        }
        .textFieldStyle(.plain)
        .foregroundStyle(Palette.ink)
        #if os(iOS)
        .textInputAutocapitalization(.never)
        #endif
        .autocorrectionDisabled(true)
        .padding(.horizontal, 18)
        .frame(minHeight: 56)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(border, lineWidth: border == Palette.hairlineStrong ? 1 : 1.5))
        .accessibilityLabel("Code")
    }
}

/// One numbered reason in the help sheet, with its fix underneath.
private struct HelpReason<Action: View>: View {
    let number: Int
    let title: String
    let detail: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 26, height: 26)
                .background(Color.white.opacity(0.85), in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline))
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.system(size: 15)).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                action().padding(.top, 4)
            }
        }
    }
}

/// Short help, only for people who need it.
struct CodeHelpSheet: View {
    let provider: MailProvider
    let email: String
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if provider == .gmail {
                        Text("That’s Google, not Mailbox: it hides the code page in these cases. Most people only need the first one.")
                            .font(.system(size: 16)).foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        HelpReason(number: 1,
                                   title: "2-Step Verification is off",
                                   detail: "Google only makes codes once it’s on. Turn it on (a text to your phone is fine), then tap Get code again.") {
                            if let url = provider.appPasswordSteps.first.flatMap({ provider.url(for: $0, email: email) }) {
                                Button { open(url) } label: {
                                    HStack(spacing: 10) {
                                        Text("Turn on 2-Step Verification")
                                        Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .bold))
                                    }
                                }
                                .buttonStyle(PillButtonStyle(kind: .primary))
                            }
                        }
                        HelpReason(number: 2,
                                   title: "Google opened a different account",
                                   detail: "Check the photo at the top right of Google’s page. If it isn’t \(email.isEmpty ? "the account you’re connecting" : email), sign in as that account.") {
                            if let url = provider.appPasswordSteps.last.flatMap({ provider.url(for: $0, email: email) }) {
                                Button { open(url) } label: {
                                    HStack(spacing: 10) {
                                        Text(email.isEmpty ? "Choose the right account" : "Sign in as \(email)")
                                            .lineLimit(1).truncationMode(.middle)
                                        Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .bold))
                                    }
                                }
                                .buttonStyle(PillButtonStyle(kind: .secondary))
                            }
                        }
                        HelpReason(number: 3,
                                   title: "You only sign in with a passkey or security key",
                                   detail: "Add a phone number or authenticator app as a 2-Step method too, then try again.") { EmptyView() }
                        HelpReason(number: 4,
                                   title: "It’s a work or school account",
                                   detail: "Whoever runs it may have codes switched off. Ask them, or use a personal Gmail.") { EmptyView() }
                    } else if let step = provider.appPasswordSteps.last {
                        Text(step.detail)
                            .font(.system(size: 17)).foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let url = provider.url(for: step, email: email) {
                            Button { open(url) } label: {
                                HStack(spacing: 10) {
                                    Text(step.buttonTitle)
                                    Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .bold))
                                }
                            }
                            .buttonStyle(PillButtonStyle(kind: .primary))
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Palette.chrome)
            .navigationTitle(provider == .gmail ? "Google said “not available”?" : "Getting your code")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 340)
        #endif
    }
}

extension MailProvider {
    var companyName: String {
        switch self {
        case .gmail: return "Google"
        case .icloud: return "Apple"
        case .yahoo: return "Yahoo"
        case .fastmail: return "Fastmail"
        case .aol: return "AOL"
        case .zoho: return "Zoho"
        case .other: return "Your provider"
        }
    }
    var passwordOwnerName: String {
        switch self {
        case .gmail: return "Gmail"
        case .icloud: return "Apple Account"
        case .yahoo: return "Yahoo"
        case .fastmail: return "Fastmail"
        case .aol: return "AOL"
        case .zoho: return "Zoho"
        case .other: return "email"
        }
    }
}

struct InputField: View {
    enum Kind { case name, email, secret, host, number }
    let title: String
    @Binding var text: String
    let kind: Kind
    @FocusState private var fieldFocused: Bool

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
            .focused($fieldFocused)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .focusOutline(fieldFocused, radius: 7)
        }
    }
}

struct SettingsView: View {
    @Environment(MailboxModel.self) private var model
    @AppStorage(AvatarPolicy.key) private var allAvatars = false
    @AppStorage("sendLaterEnabled") private var sendLaterEnabled = false
    @AppStorage(UndoSend.key) private var undoSendSeconds = 10
    @AppStorage(CompactList.key) private var compactList = true
    @AppStorage("showOriginalDesign") private var showOriginalDesign = false
    @AppStorage(OfflineLine.key) private var showOffline = false
    @AppStorage(RowLabels.key) private var showRowLabels = true
    @AppStorage(PackagesSetting.key) private var showPackages = true
    @AppStorage(NoReplyCards.key) private var noReplyCards = true
    @AppStorage(TapToCopyCodes.key) private var tapToCopyCodes = false
    @AppStorage(SummaryAutoOpen.key) private var summaryAutoOpen = SummaryAutoOpen.off.rawValue
    @AppStorage(SpamWholeSender.key) private var spamWholeSender = true
    @AppStorage(LearnHabits.key) private var learnHabits = true
    @AppStorage(OnDeviceWriter.key) private var onDeviceSummaries = true
    @State private var showPlans = false
    @State private var plansPreview: BackgroundTheme?
    @State private var showAdd = false
    @State private var confirmRemove: MailAccount?

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                section("Accounts") {
                    ForEach(model.accounts) { account in
                        HStack(spacing: 14) {
                            AccountPhotoEditor(account: account)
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
                    // Added on the other device: only the address travels, so each needs its own code here.
                    ForEach(model.accountsElsewhere) { account in
                        HStack(spacing: 14) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink2)
                                .frame(width: 40, height: 40)
                                .background(Palette.sunk, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.email).font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                    .lineLimit(1).truncationMode(.middle)
                                Text("Added on your other device").font(.system(.footnote)).foregroundStyle(Palette.ink2)
                            }
                            Spacer()
                            Button("Not here") { model.dismissElsewhere(account) }
                                .font(.system(.subheadline)).foregroundStyle(Palette.ink2)
                                .frame(minHeight: 44).buttonStyle(.plain)
                            Button("Add") {
                                model.addAccountPrefill = account
                                if model.canAddAccount { showAdd = true } else { showPlans = true }
                            }
                            .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Palette.blue)
                            .frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                        }
                    }
                    // Free includes one account; another one opens the plans.
                    Button { if model.canAddAccount { showAdd = true } else { showPlans = true } } label: {
                        Label("Add another account", systemImage: "plus")
                    }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    if !model.canAddAccount {
                        Text("Free includes one email account. Premium adds as many as you like.")
                            .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }

                section("Smart sorting") {
                    Text("Sorting runs on this device: junk and newsletters go to Noise, bills, codes and people stay in your Inbox, and key facts like amounts due and delivery days show at the top of an email.")
                        .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle(isOn: $learnHabits) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Learn from what I do").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Senders you never open for a few weeks move to Noise. People you write to, starred mail and account alerts always stay. On this device only.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.blue)
                    if OnDeviceWriter.isAvailable {
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $onDeviceSummaries) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Summaries on this device").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("This iPhone or Mac writes the one-line summaries itself. Nothing leaves your device.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                    }
                    Divider().overlay(Palette.hairline).padding(.vertical, 6)
                    Toggle(isOn: Binding(get: { model.serverAssistOn }, set: { on in
                        if on && !model.isPremium { showPlans = true } else { model.smartSorting = on }
                    })) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("Server summaries & quick replies").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                PremiumBadge()
                            }
                            Text("Off by default. Turn on for one-line summaries, quick replies, describe-it search and a second check on uncertain spam. When on, the sender, subject and a short preview of new emails go to Mailbox’s server; nothing is stored there.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.blue)
                    if !model.isPremium {
                        Button { showPlans = true } label: {
                            Label("On the Free plan — see plans", systemImage: "lock")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(Palette.ink)
                        }
                        .buttonStyle(.plain)
                    }
                    Divider().overlay(Palette.hairline).padding(.vertical, 6)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Open summaries automatically").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                        Text("Show the one-line summary already open when you read these emails. Otherwise tap Summary to see it.")
                            .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Picker("Open summaries automatically", selection: $summaryAutoOpen) {
                        ForEach(SummaryAutoOpen.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(!model.serverAssistOn && !(OnDeviceWriter.isAvailable && onDeviceSummaries))
                }

                section("Filtering") {
                    NavigationLink { RulesView() } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Rules").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(model.rules.isEmpty ? "When an email is from… or says… then put it here, mark it read or keep it quiet."
                                                         : "\(model.rules.filter(\.enabled).count) on · \(model.rules.reduce(0) { $0 + $1.hits }) emails caught")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline)
                    NavigationLink { SaleSeasonsView() } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Sale seasons").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(SaleSeasonsSetting.active().map { "On now: \($0.title)" }
                                     ?? "Keeps the flood of sale emails around big sale days out of your Inbox.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline)
                    Toggle(isOn: $model.tidyServer) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Tidy my inbox everywhere").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Files Noise into a “Noise” folder (a label on Gmail) and spam into Spam on your mail server, so the web and your other apps stay clean too. Nothing is deleted.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.blue)
                    Divider().overlay(Palette.hairline)
                    Toggle(isOn: $spamWholeSender) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Spam removes everything from that sender").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Marking one email as spam moves all their other emails to Spam too, and anything new they send goes straight there. Turn off to move only the one email.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Palette.blue)
                }

                section("Writing") {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Undo send").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("After you tap Send, Mailbox waits this long before the email goes out, so you can take it back.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Picker("Undo send", selection: $undoSendSeconds) {
                            ForEach(UndoSend.choices, id: \.self) { Text($0 == 0 ? "Off" : "\($0) sec").tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    Divider().overlay(Palette.hairline).padding(.vertical, 6)
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Binding(get: { sendLaterEnabled && model.isPremium }, set: { on in
                            if on && !model.isPremium { showPlans = true } else { sendLaterEnabled = on }
                        })) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text("Send later").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                    PremiumBadge()
                                }
                                Text("Adds “Send later” to the compose menu. Emails wait on your device and go out at the time you pick.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        if !model.isPremium {
                            Button { showPlans = true } label: {
                                Label("On the Free plan — see plans", systemImage: "lock")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                section("Appearance") {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Sender initials").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Coloured circles beside senders in the list.")
                                .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                        }
                        Picker("Sender initials", selection: $allAvatars) {
                            Text("Important & money only").tag(false)
                            Text("All emails").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $compactList) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Compact list (BlackBerry style)").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("One line per email — status, time, sender, subject — under full-date bands. Turn off for roomier rows with summaries.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $showOriginalDesign) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Show emails in their original design").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(showOriginalDesign
                                     ? "Emails look the way the sender designed them, with images. Senders may be able to tell when you open them."
                                     : "Emails are shown as clean text, so senders can’t tell when you open them.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $showRowLabels) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Show labels in the email list").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("A short word at the end of a row: Package, Bill due, Sign or Paid.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $tapToCopyCodes) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Tap a code email to copy the code").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("Sign-in and verification emails show their code in the list. One tap copies it without opening the email.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $noReplyCards) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Open no-reply emails as a card").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("Emails from noreply addresses open as a light card you swipe away, with no Reply box, since nobody reads replies to them.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $showPackages) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Show packages in Inbox").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("Orders on their way, read from shipping emails on this device, folded at the top of your Inbox. Delivered ones send a quiet notice with no sound or banner.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                        Divider().overlay(Palette.hairline).padding(.vertical, 6)
                        Toggle(isOn: $showOffline) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Show when you’re offline").font(.system(.body, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text("A small grey line under the title when Mailbox hasn’t been able to check for mail for a while. Off: it keeps retrying quietly.")
                                    .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Palette.blue)
                    }
                }

                section("Theme") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(model.isPremium ? "Pick the colour behind your mail." : "Porcelain is included. The other five come with Premium.")
                            .font(.system(.footnote)).foregroundStyle(Palette.ink2)
                        ThemePicker(onLocked: { plansPreview = $0; showPlans = true })
                    }
                }

                section("Notifications") { NotificationSettingsRow() }

                ruleSection("Always in Inbox", senders: model.inboxSenders, empty: "Senders you say yes to appear here.")
                ruleSection("Always in Noise", senders: model.noiseSenders, empty: "Senders you send to Noise or unsubscribe from appear here.")
                ruleSection("Blocked", senders: model.blockedSenders, empty: "No one yet. Blocked senders go straight to Spam.")

                #if os(macOS)
                section("Mac") {
                    LaunchAtLoginToggle()
                    Divider().overlay(Palette.hairline).padding(.vertical, 6)
                    UpdateSettings()
                }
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
                    Text(AppVersion.line).font(.system(.footnote)).foregroundStyle(Palette.ink3)
                        .textSelection(.enabled)
                }
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.chrome)
        .navigationTitle("Settings")
        .sheet(isPresented: $showPlans, onDismiss: { plansPreview = nil }) {
            PlansSheet(previewTheme: plansPreview).environment(model).dismissOnOutsideClick()
        }
        .sheet(isPresented: $showAdd) { AddAccountView().dismissOnOutsideClick() }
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
        VStack(alignment: .leading, spacing: 10) {
            // Bold, normal-case titles and solid white cards, so each group stands out from the background.
            Text(title)
                .font(.system(.title3, weight: .bold))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) { content() }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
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
                item("Smart sorting (optional)", "Smart sorting is off until you turn it on in Settings. When it’s on, the sender, subject and a short preview (up to about 600 characters) of new emails — plus the text of an email you open, for quick replies, and the words you type into search (never the emails themselves) — are sent securely to Mailbox’s server to double-check spam, write one-line summaries and suggest replies. This text is processed to give you an answer and isn’t stored by Mailbox or used for advertising. While it’s off, nothing leaves your device except the connection to your email provider.")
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

/// The small "Premium" tag beside a paid setting.
struct PremiumBadge: View {
    var body: some View {
        Text("Premium")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Palette.snoozeInk)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Palette.snoozeTint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}


/// "Mailbox 1.0 · build 245": the version and the build number the release pipeline stamps on every copy.
enum AppVersion {
    static var line: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty || build == "1" ? "Mailbox \(version)" : "Mailbox \(version) · build \(build)"
    }
}

#if os(macOS)
/// "Get the code on your iPhone": a QR code that opens Google's code page on the phone, where
/// Google's passkey check just works. The copied code reaches this Mac through Universal Clipboard.
struct PhoneQRCard: View {
    let url: URL
    let company: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            qr
                .interpolation(.none)
                .resizable()
                .frame(width: 128, height: 128)
                .padding(10)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
                .accessibilityLabel("QR code that opens \(company)’s code page on your iPhone")
            VStack(alignment: .leading, spacing: 8) {
                Text("Easiest on your iPhone").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                VStack(alignment: .leading, spacing: 4) {
                    Text("1. Point your iPhone’s camera at the code.")
                    Text("2. Name it Mailbox and tap Create.")
                    Text("3. Copy the code. It shows up here to paste.")
                }
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
                Button("Or open \(company)’s page on this Mac") { openURL(url) }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .buttonStyle(.plain)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
    }

    private var qr: Image {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        let context = CIContext()
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = context.createCGImage(output, from: output.extent) else {
            return Image(systemName: "qrcode")
        }
        return Image(decorative: cg, scale: 1)
    }
}
#endif
