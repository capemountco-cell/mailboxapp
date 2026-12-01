import SwiftUI
import MailboxCore

/// Thin progress bar for plan usage.
struct UsageBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.hairline)
                AccentFill(radius: 8)
                    .frame(width: max(6, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Usage")
        .accessibilityValue("\(Int(min(max(fraction, 0), 1) * 100)) percent")
    }
}

/// Plans: what Free includes, what Premium adds, and the prices. Checkout opens Stripe's secure page.
struct PlansSheet: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var choice: PremiumPlan = .yearly
    @State private var busy = false
    @State private var waiting = false
    @State private var note: String?
    /// The locked theme someone tapped: the sheet shows it behind the plans.
    var previewTheme: BackgroundTheme? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let t = previewTheme, !model.isPremium {
                    Text("\(t.title) is a Premium theme")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink2)
                        .padding(.bottom, -14)
                }
                HStack {
                    Text(model.isPremium ? "You’re on Premium" : "Mailbox Premium")
                        .font(.system(size: 24, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.ink2)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                if model.isPremium { premiumBody } else { freeBody }
            }
            .padding(24)
        }
        .frame(maxWidth: 460)
        .background {
            if let t = previewTheme, !model.isPremium { AppBackground(preview: t) } else { Palette.paper.ignoresSafeArea() }
        }
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
        .task(id: waiting) {
            // While the payment page is open, check every few seconds until it's paid.
            guard waiting else { return }
            for _ in 0..<200 {
                if await model.checkBilling() { waiting = false; return }
                if model.pendingCheckout == nil { waiting = false; return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
            waiting = false
        }
    }

    @ViewBuilder private var freeBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This month: \(min(model.summariesThisMonth, model.freeSummaryLimit)) of \(model.freeSummaryLimit) free summaries")
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink2)
            UsageBar(fraction: Double(model.summariesThisMonth) / Double(model.freeSummaryLimit))
        }

        VStack(alignment: .leading, spacing: 10) {
            feature("Spam and noise filtering", free: true)
            feature("One email account", free: true)
            feature("30 on-device summaries a month", free: true)
            feature("Unlimited accounts and summaries", free: false)
            feature("Server summaries and quick replies", free: false)
            feature("All six background themes", free: false)
            feature("Describe-it search and file finder", free: false)
            feature("Send later", free: false)
        }

        VStack(spacing: 8) {
            plan(.monthly, note: "3-day free trial")
            plan(.yearly, note: "3-day free trial · best value")
            plan(.lifetime, note: "Pay once, yours forever")
        }

        VStack(spacing: 10) {
            Button { Task { await checkout() } } label: {
                HStack(spacing: 8) {
                    if busy || waiting { ProgressView().tint(Palette.cream) }
                    Text(waiting ? "Waiting for payment…" : checkoutTitle)
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.cream)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(AccentFill(radius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy || waiting)

            Text(waiting ? "Finish on the secure Stripe page. Mailbox unlocks by itself when you come back."
                         : choice.hasTrial ? "Free for 3 days, then \(choice.price). Cancel any time. Works on all your devices."
                                           : "One payment of $19.99. Works on all your devices.")
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)

            if let note {
                Text(note)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button { Task { await restore() } } label: {
                Text("Restore purchase")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink2)
                    .frame(minHeight: 44)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
        }
    }

    @ViewBuilder private var premiumBody: some View {
        // A small celebration card in the theme's colours: the app mark, your plan, a thank-you.
        HStack(spacing: 14) {
            AppMark(size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.premiumPlan.map { "\($0.title) plan" } ?? "Premium")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(model.premiumPlan == .lifetime ? "Yours for good — nothing to renew." : "Thank you for supporting Mailbox.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Palette.ink2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppBackground().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))

        VStack(alignment: .leading, spacing: 12) {
            Text("Everything’s unlocked")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink2)
            unlocked("Unlimited email accounts",
                     detail: model.accounts.count == 1 ? "1 connected" : "\(model.accounts.count) connected")
            unlocked("Unlimited smart summaries", detail: "\(model.summariesThisMonth) this month")
            unlocked("Describe-it search and file finder")
            unlocked("Server summaries and quick replies")
            unlocked("Send later")
            unlocked("All six background themes")
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("Your background")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink2)
            ThemePicker(onLocked: { _ in })
        }

        if model.premiumPlan != .lifetime {
            // Quiet, at the bottom: the thing you rarely need.
            Button { Task { await manage() } } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) }
                    Text("Change or cancel subscription")
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
        }
        if let note {
            Text(note).font(.system(size: 13)).foregroundStyle(Palette.ink2)
        }
    }

    private func unlocked(_ text: String, detail: String? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(AccentCircle())
            Text(text).font(.system(size: 14.5)).foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            if let detail {
                Text(detail).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Palette.ink2)
            }
        }
    }

    private var checkoutTitle: String {
        choice.hasTrial ? "Start 3-day free trial" : "Buy Lifetime — $19.99"
    }

    private func checkout() async {
        busy = true
        note = nil
        defer { busy = false }
        if let url = await model.startCheckout(choice) {
            openURL(url)
            waiting = true
        } else {
            note = "Couldn’t open checkout. Check your connection and try again."
        }
    }

    private func restore() async {
        busy = true
        note = nil
        defer { busy = false }
        if await model.restorePurchase() {
            note = nil
        } else {
            note = "No purchase found for \(model.accounts.map(\.email).joined(separator: ", ")). Use the same email you paid with, added as an account."
        }
    }

    private func manage() async {
        busy = true
        note = nil
        defer { busy = false }
        if let url = await model.manageSubscriptionLink() {
            openURL(url)
        } else {
            note = "Couldn’t open the subscription page. Try again in a moment."
        }
    }

    private func feature(_ text: String, free: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 18)
            Text(text).font(.system(size: 14)).foregroundStyle(Palette.ink)
            Spacer()
            Text(free ? "Free" : "Premium")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(free ? Palette.ink2 : Palette.ink)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(free ? Palette.sunk : Palette.raised, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    private func plan(_ p: PremiumPlan, note: String) -> some View {
        let selected = choice == p
        return Button { choice = p } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? Palette.ink : Palette.ink3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(note).font(.system(size: 12)).foregroundStyle(Palette.ink2)
                }
                Spacer()
                Text(p.price).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .background(selected ? Palette.sunk : Palette.paper, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(selected ? Palette.ink : Palette.hairline, lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .disabled(waiting)
    }
}


/// Shown only on the Free plan, once 80% of this month's smart summaries are used (and again at 100%).
struct UsageBanner: View {
    @Environment(MailboxModel.self) private var model
    var onUpgrade: () -> Void

    var body: some View {
        let _ = model.bannerTick
        if let level = model.usageBannerLevel {
            let used = min(model.summariesThisMonth, model.freeSummaryLimit)
            let reset = model.summariesResetDate.formatted(.dateTime.month(.abbreviated).day())
            let tone: Tone = level == 100 ? .bad : .warn
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tone.ink)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(level == 100 ? "All \(model.freeSummaryLimit) smart summaries used" : "\(used) of \(model.freeSummaryLimit) smart summaries used")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tone.ink)
                    Text(level == 100 ? "New emails won’t get a one-line summary until \(reset)."
                                      : "When you run out, new emails won’t get a summary until \(reset).")
                        .font(.system(size: 13.5))
                        .foregroundStyle(tone.ink.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: onUpgrade) {
                        Text("Upgrade for unlimited")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(tone.ink)
                            .underline()
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button { withAnimation(.easeOut(duration: 0.2)) { model.dismissUsageBanner() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tone.ink)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 12)
            .toneBlock(tone, radius: 7)
            .transition(.opacity.combined(with: .move(edge: .top)))
            .accessibilityElement(children: .contain)
        }
    }
}
