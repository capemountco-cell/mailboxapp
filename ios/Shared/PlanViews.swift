import SwiftUI
import MailboxCore

/// Thin progress bar for plan usage.
struct UsageBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hairline)
                Capsule().fill(Palette.ink)
                    .frame(width: max(6, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Usage")
        .accessibilityValue("\(Int(min(max(fraction, 0), 1) * 100)) percent")
    }
}

/// Plans: what Free includes, what Premium adds, and the prices.
struct PlansSheet: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice = "yearly"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Mailbox Premium")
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

            VStack(alignment: .leading, spacing: 8) {
                Text("This month: \(min(model.summariesThisMonth, model.freeSummaryLimit)) of \(model.freeSummaryLimit) free smart summaries")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.ink2)
                UsageBar(fraction: Double(model.summariesThisMonth) / Double(model.freeSummaryLimit))
            }

            VStack(alignment: .leading, spacing: 10) {
                feature("Spam and noise filtering", free: true)
                feature("One email account", free: true)
                feature("30 smart summaries a month", free: true)
                feature("Unlimited accounts and summaries", free: false)
                feature("Describe-it search and file finder", free: false)
                feature("Quick replies", free: false)
            }

            VStack(spacing: 8) {
                plan("monthly", title: "Monthly", price: "$0.99 / month", note: "3-day free trial")
                plan("yearly", title: "Yearly", price: "$9.99 / year", note: "3-day free trial · best value")
                plan("lifetime", title: "Lifetime", price: "$19.99 once", note: "Pay once, yours forever")
            }

            VStack(spacing: 8) {
                Text("Checkout")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Palette.ink.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text("Secure checkout is being set up and will open right here very soon. Works on all your devices.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(maxWidth: 460)
        .background(Palette.paper)
        #if os(macOS)
        .frame(width: 460)
        #endif
    }

    private func feature(_ text: String, free: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(free ? Palette.archive : Palette.ink)
                .frame(width: 18)
            Text(text).font(.system(size: 14)).foregroundStyle(Palette.ink)
            Spacer()
            Text(free ? "Free" : "Premium")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(free ? Palette.moneyInk : Palette.ink)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(free ? Palette.moneyTint : Palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func plan(_ id: String, title: String, price: String, note: String) -> some View {
        let selected = choice == id
        return Button { choice = id } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? Palette.ink : Palette.ink3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(note).font(.system(size: 12)).foregroundStyle(Palette.ink2)
                }
                Spacer()
                Text(price).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 58)
            .background(selected ? Palette.sunk : Palette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Palette.ink : Palette.hairline, lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(level == 100 ? Palette.importantInk : Palette.snoozeInk)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(level == 100 ? "All \(model.freeSummaryLimit) smart summaries used" : "\(used) of \(model.freeSummaryLimit) smart summaries used")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Text(level == 100 ? "New emails won’t get a one-line summary until \(reset)."
                                      : "When you run out, new emails won’t get a summary until \(reset).")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: onUpgrade) {
                        Text("Upgrade for unlimited")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Palette.blue)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button { withAnimation(.easeOut(duration: 0.2)) { model.dismissUsageBanner() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink2)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 12)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
            .accessibilityElement(children: .contain)
        }
    }
}
