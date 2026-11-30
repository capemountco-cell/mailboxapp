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
            VStack(alignment: .leading, spacing: 0) {
                // One calm line of explanation, then two small actions that never wrap.
                Text("Newsletters, promotions and automated mail wait here. They never notify you.")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.top, 12)
                HStack(spacing: 10) {
                    Button { confirmClear = true } label: {
                        Label("Clear all", systemImage: "checkmark")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(Palette.cream)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(total == 0)
                    .opacity(total == 0 ? 0.4 : 1)
                    Button(action: onShowSpam) {
                        Text("Spam")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(Palette.sunk, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 12)
                .padding(.bottom, 8)

                HStack(spacing: 22) {
                    filterTab("All", value: nil)
                    filterTab("Newsletters", value: .newsletter)
                    filterTab("Receipts", value: .receipt)
                    Spacer()
                }
                .padding(.horizontal, Metrics.gutter)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }

                if let note {
                    Label(note, systemImage: "checkmark.circle")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(.horizontal, Metrics.gutter)
                        .padding(.top, 12)
                }

                if groups.isEmpty {
                    EmptyState(folder: .noise).padding(.top, 40)
                } else {
                    ForEach(groups) { g in
                        group(g)
                        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, Metrics.gutter + 48)
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .background(Color.clear)
        .refreshable { await model.refresh() }
        .confirmationDialog("Archive everything in Noise?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Archive \(total) emails") { model.clearNoise() }
        } message: {
            Text("They stay in your email account’s archive. Nothing is deleted.")
        }
    }

    private func filterTab(_ title: String, value: MailCategory?) -> some View {
        let selected = filter == value
        return Button { filter = value } label: {
            Text(title)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.ink : Palette.ink2)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(selected ? Palette.ink : .clear).frame(height: 2) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A flat row per sender (no card): name, count, latest subject, then small text actions.
    private func group(_ g: MailboxModel.SenderGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { onOpen(g.latest) } label: {
                HStack(alignment: .top, spacing: 12) {
                    Avatar(address: g.latest.from, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(g.name).font(.system(size: 16, weight: g.unread > 0 ? .bold : .medium))
                                .foregroundStyle(Palette.ink).lineLimit(1)
                            Spacer()
                            Text(g.count == 1 ? "1 email" : "\(g.count) emails")
                                .font(.system(size: 13)).foregroundStyle(Palette.ink2)
                        }
                        Text(g.latest.subject).font(.system(size: 14.5)).foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the latest email from this sender")

            HStack(spacing: 18) {
                if model.unsubscribed.contains(g.address) {
                    Label("Unsubscribed", systemImage: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink2)
                        .frame(minHeight: 36)
                } else if g.unsubscribe != nil {
                    Button { Task { await unsubscribe(g) } } label: {
                        if working.contains(g.address) { ProgressView() } else { Text("Unsubscribe") }
                    }
                    .buttonStyle(TextActionStyle(strong: true))
                }
                Button("Keep in Inbox") { model.setRule(.inbox, for: g.address) }
                    .buttonStyle(TextActionStyle())
                Button("Block") { model.setRule(.block, for: g.address) }
                    .buttonStyle(TextActionStyle())
                Spacer(minLength: 0)
            }
            .padding(.leading, 48)
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 12)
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
            .background(kind == .dark ? Palette.ink : Palette.track, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Small text-only action (for rows), with a 44pt-tall hit area.
struct TextActionStyle: ButtonStyle {
    var strong = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(strong ? Palette.ink : Palette.ink2)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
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
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairline))
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 8)
        }
    }
}
