import SwiftUI
import MailboxCore

/// Noise: everything automated, grouped by sender so cleanup is one tap per sender.
struct NoiseView: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.openURL) private var openURL
    var search: String = ""
    var onOpen: (MailMessage) -> Void
    var onShowSpam: () -> Void

    @State private var filter: MailCategory?
    @State private var working: Set<String> = []
    @State private var note: String?
    @State private var confirmClear = false

    var body: some View {
        let groups = model.noiseGroups(category: filter, search: search)
        let total = model.count(.noise, unreadOnly: false)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(model.summary.keptOutToday)")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .foregroundStyle(Palette.ink)
                                .contentTransition(.numericText())
                            Text("kept out of your Inbox today")
                                .font(.system(.subheadline, weight: .medium))
                                .foregroundStyle(Palette.ink2)
                        }
                        Text("Newsletters, promotions and automated mail wait here. They never notify you, and your rules always win.")
                            .font(.system(.footnote))
                            .foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Button { confirmClear = true } label: { Label("Clear all \(total)", systemImage: "checkmark") }
                                .buttonStyle(PillButtonStyle(kind: .primary, fullWidth: true))
                                .disabled(total == 0)
                            Button(action: onShowSpam) {
                                Label("Spam \(model.count(.spam, unreadOnly: false))", systemImage: "xmark.shield.fill")
                            }
                            .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(title: "All", count: total, selected: filter == nil) { filter = nil }
                    Chip(title: "Newsletters", count: model.count(.noise, category: .newsletter, unreadOnly: false),
                         color: Palette.list, selected: filter == .newsletter) { filter = filter == .newsletter ? nil : .newsletter }
                    Chip(title: "Receipts", count: model.count(.noise, category: .receipt, unreadOnly: false),
                         color: Palette.archive, selected: filter == .receipt) { filter = filter == .receipt ? nil : .receipt }
                }
                .fixedSize()
                }

                if let note {
                    Label(note, systemImage: "checkmark.circle.fill")
                        .font(.system(.footnote, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.archive.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if groups.isEmpty {
                    EmptyState(folder: .noise)
                } else {
                    Eyebrow(text: "By sender · busiest first")
                    ForEach(groups) { g in group(g) }
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.vertical, 8)
        }
        .background(Palette.paper)
        .refreshable { await model.refresh() }
        .confirmationDialog("Archive everything in Noise?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Archive \(total) emails") { model.clearNoise() }
        } message: {
            Text("They stay in your email account’s archive. Nothing is deleted.")
        }
    }

    private func group(_ g: MailboxModel.SenderGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { onOpen(g.latest) } label: {
                HStack(alignment: .top, spacing: 12) {
                    Avatar(address: g.latest.from, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(g.name).font(.system(.body, weight: g.unread > 0 ? .bold : .semibold))
                                .foregroundStyle(Palette.ink).lineLimit(1)
                            Spacer()
                            Text(g.count == 1 ? "1 email" : "\(g.count) emails")
                                .font(.system(.caption, weight: .semibold)).foregroundStyle(Palette.ink2)
                        }
                        Text(g.latest.subject).font(.system(.subheadline)).foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the latest email from this sender")

            HStack(spacing: 8) {
                if model.unsubscribed.contains(g.address) {
                    Label("Unsubscribed", systemImage: "checkmark")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.archive)
                        .frame(maxWidth: .infinity, minHeight: 44)
                } else if g.unsubscribe != nil {
                    Button { Task { await unsubscribe(g) } } label: {
                        if working.contains(g.address) { ProgressView() } else { Text("Unsubscribe") }
                    }
                    .buttonStyle(SmallActionStyle(kind: .dark))
                }
                Button("Keep in Inbox") { model.setRule(.inbox, for: g.address) }
                    .buttonStyle(SmallActionStyle(kind: .light))
                Button("Block") { model.setRule(.block, for: g.address) }
                    .buttonStyle(SmallActionStyle(kind: .light))
            }
        }
        .padding(14)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.hairline))
    }

    private func unsubscribe(_ g: MailboxModel.SenderGroup) async {
        working.insert(g.address)
        defer { working.remove(g.address) }
        switch await model.unsubscribe(from: g.address) {
        case .done:
            note = "Unsubscribed from \(g.name). Anything they still send stays in Noise."
        case .openPage(let url):
            note = "\(g.name) needs you to confirm on their page. We’ll keep them in Noise meanwhile."
            openURL(url)
        case .unavailable:
            note = "\(g.name) doesn’t offer unsubscribe. Tap Block to hide them for good."
        }
    }
}

struct SmallActionStyle: ButtonStyle {
    enum Kind { case dark, light }
    var kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(kind == .dark ? Palette.cream : Palette.ink)
            .background(kind == .dark ? Palette.ink : Palette.track, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

/// First-time senders wait here for a yes or no (like a doorbell, not a door).
struct ScreenerStrip: View {
    @Environment(MailboxModel.self) private var model
    var onOpen: (MailMessage) -> Void

    var body: some View {
        let people = model.screener
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Eyebrow(text: people.count == 1 ? "1 new sender" : "\(people.count) new senders", color: Palette.blue)
                    Spacer()
                    Text("Want to hear from them?").font(.system(.caption, weight: .medium)).foregroundStyle(Palette.ink2)
                }
                ForEach(people.prefix(2)) { m in
                    VStack(alignment: .leading, spacing: 10) {
                        Button { onOpen(m) } label: {
                            HStack(spacing: 10) {
                                Avatar(address: m.from, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.from.displayName).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Palette.ink)
                                    Text(m.subject).font(.system(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        HStack(spacing: 8) {
                            Button("Yes") { model.setRule(.inbox, for: m.from.address) }
                                .buttonStyle(SmallActionStyle(kind: .dark))
                            Button("Noise") { model.setRule(.noise, for: m.from.address) }
                                .buttonStyle(SmallActionStyle(kind: .light))
                            Button("Block") { model.setRule(.block, for: m.from.address) }
                                .buttonStyle(SmallActionStyle(kind: .light))
                        }
                    }
                    .padding(12)
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline))
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 8)
        }
    }
}
