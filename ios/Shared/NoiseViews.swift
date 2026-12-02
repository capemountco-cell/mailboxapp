import SwiftUI
import MailboxCore

/// Noise: everything automated, grouped by sender so cleanup is one tap per sender.
struct NoiseView: View {
    /// Sale seasons settings, opened from the note at the top while a season is on.
    @State private var showSeasons = false
    @Environment(MailboxModel.self) private var model
    @Environment(\.openURL) private var openURL
    var search: String = ""
    var onOpen: (MailMessage) -> Void
    var onShowSpam: () -> Void

    @State private var filter: MailCategory?
    @State private var working: Set<String> = []
    @State private var note: String?
    @State private var confirmClear = false
    @State private var keepIssues: MailboxModel.SenderGroup?

    var body: some View {
        let groups = model.noiseGroups(category: filter, search: search)
        let total = model.count(.noise, unreadOnly: false) + model.count(.newsletters, unreadOnly: false)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // One calm line of explanation, then two small actions that never wrap.
                Text("Newsletters, promotions and automated mail wait here. They never notify you.")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.top, 12)
                if let season = SaleSeasonsSetting.active() {
                    SaleSeasonNote(season: season) { showSeasons = true }
                        .padding(.horizontal, Metrics.gutter)
                        .padding(.top, 10)
                }
                HStack(spacing: 10) {
                    Button { withAnimation(.snappy) { confirmClear = true } } label: {
                        Label("Archive All", systemImage: "archivebox")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairlineStrong))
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
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairlineStrong))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 12)
                .padding(.bottom, 8)

                // Asks right under Archive All (not at the bottom of the screen), so the answer is a short reach away.
                if confirmClear {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Archive all \(total) emails in Noise?")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("They stay in your email account’s archive. Nothing is deleted.")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: 8) {
                            Button {
                                withAnimation(.snappy) { confirmClear = false }
                                model.clearNoise()
                            } label: { Text("Archive \(total)") }
                                .buttonStyle(PillButtonStyle(kind: .primary))
                            Button { withAnimation(.snappy) { confirmClear = false } } label: { Text("Cancel") }
                                .buttonStyle(PillButtonStyle(kind: .secondary))
                        }
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairlineStrong))
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Centred, like the Inbox tabs.
                HStack(spacing: 18) {
                    filterTab("All", value: nil)
                    filterTab("Newsletters", value: .newsletter)
                    filterTab("Promotions", value: .promotion)
                    filterTab("Receipts", value: .receipt)
                }
                .frame(maxWidth: .infinity)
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
                    // Grouped under the same centred day bands as Inbox and Later, newest first,
                    // by each sender's latest email.
                    VStack(spacing: 0) {
                        ForEach(Self.byDay(groups), id: \.title) { day in
                            Text(day.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(day.title == "Today" ? Palette.ink : Palette.ink2)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .frame(height: 24)
                                .background {
                                    Palette.chrome
                                        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
                                }
                            ForEach(day.items) { g in group(g) }
                        }
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .background(Color.clear)
        .sheet(isPresented: $showSeasons) {
            NavigationStack { SaleSeasonsView() }.environment(model).dismissOnOutsideClick()
        }
        // Pull to refresh lets go straight away: the only loading sign is the small one beside the title.
            .refreshable { Task { await model.refresh() } }
        .sheet(item: $keepIssues) { g in
            KeepIssuesSheet(address: g.address, name: g.name).dismissOnOutsideClick()
        }

    }

    /// Sender groups split by the day of their latest email, newest day first.
    static func byDay(_ groups: [MailboxModel.SenderGroup]) -> [(title: String, items: [MailboxModel.SenderGroup])] {
        var out: [(String, [MailboxModel.SenderGroup])] = []
        for g in groups.sorted(by: { $0.latest.date > $1.latest.date }) {
            let t = MailList.bandTitle(g.latest.date)
            if out.last?.0 == t { out[out.count - 1].1.append(g) } else { out.append((t, [g])) }
        }
        return out.map { (title: $0.0, items: $0.1) }
    }

    private func filterTab(_ title: String, value: MailCategory?) -> some View {
        let selected = filter == value
        return Button { filter = value } label: {
            Text(title)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.ink : Palette.ink2)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { (selected ? AnyView(AccentFill(radius: 1)) : AnyView(Color.clear)).frame(height: 2) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// One line per sender, set like the inbox's rows: mark · count · sender · latest subject.
    /// The actions sit at the end of the line on the Mac and in a small menu on iPhone.
    private func group(_ g: MailboxModel.SenderGroup) -> some View {
        HStack(spacing: 8) {
            Button { onOpen(g.latest) } label: {
                HStack(spacing: 8) {
                    Image(systemName: g.unread > 0 ? "envelope.fill" : "envelope.open")
                        .font(.system(size: 12, weight: g.unread > 0 ? .semibold : .regular))
                        .foregroundStyle(g.unread > 0 ? Palette.blue : Palette.ink3)
                        .frame(width: 16)
                    Text(g.count > 999 ? "999+" : "\(g.count)")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(Palette.ink2)
                        .frame(width: 34, alignment: .leading)
                        .lineLimit(1)
                    Text(g.name)
                        .font(.system(size: 13.5, weight: g.unread > 0 ? .bold : .regular))
                        .foregroundStyle(g.unread > 0 ? Palette.ink : Color(hex: 0x2A3335))
                        .frame(width: CompactRow.senderWidth, alignment: .leading)
                        .lineLimit(1)
                    Text(g.latest.subject.isEmpty ? "(no subject)" : g.latest.subject)
                        .font(.system(size: 13.5, weight: g.unread > 0 ? .semibold : .regular))
                        .foregroundStyle(g.unread > 0 ? Palette.ink : Color(hex: 0x2A3335))
                        .lineLimit(1)
                        #if os(macOS)
                        .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
                        #else
                        .frame(maxWidth: .infinity, alignment: .leading)
                        #endif
                }
                .frame(minHeight: CompactRow.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(g.name), \(g.count) emails. \(g.latest.subject)")
            .accessibilityHint("Opens the latest email from this sender")
            actions(g)
        }
        .padding(.horizontal, Metrics.gutter)
        .contextMenu { menuItems(g) }
    }

    @ViewBuilder private func actions(_ g: MailboxModel.SenderGroup) -> some View {
        #if os(macOS)
        // Every action fits on wide windows; on narrower ones the rest fold into a "More" menu,
        // so nothing is ever cut off at the edge of the list.
        ViewThatFits(in: .horizontal) {
            fullActions(g)
            HStack(spacing: 14) { unsubscribeAction(g); moreMenu(g) }
            moreMenu(g)
        }
        .layoutPriority(1)
        #else
        Menu { menuItems(g) } label: {
            Group {
                if working.contains(g.address) { ProgressView().controlSize(.mini) }
                else { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)) }
            }
            .foregroundStyle(Palette.ink2)
            .frame(width: 36, height: CompactRow.rowHeight)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Actions for \(g.name)")
        #endif
    }

    #if os(macOS)
    @ViewBuilder private func unsubscribeAction(_ g: MailboxModel.SenderGroup) -> some View {
        if model.unsubscribed.contains(g.address) {
            Label("Unsubscribed", systemImage: "checkmark")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.ink3)
                .fixedSize()
        } else if g.unsubscribe != nil {
            Button { Task { await unsubscribe(g) } } label: {
                if working.contains(g.address) { ProgressView().controlSize(.mini) } else { Text("Unsubscribe") }
            }
            .buttonStyle(RowTextAction(strong: true))
        }
    }

    private func moreMenu(_ g: MailboxModel.SenderGroup) -> some View {
        Menu {
            Button { model.setRule(.inbox, for: g.address) } label: { Label("Keep in Inbox", systemImage: "tray") }
            Button { keepIssues = g } label: { Label("Keep only issues like this…", systemImage: "line.3.horizontal.decrease") }
            Button(role: .destructive) { model.setRule(.block, for: g.address) } label: { Label("Block", systemImage: "nosign") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink2)
                .frame(width: 28, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .accessibilityLabel("More actions for \(g.name)")
    }

    private func fullActions(_ g: MailboxModel.SenderGroup) -> some View {
        HStack(spacing: 14) {
            if model.unsubscribed.contains(g.address) {
                Label("Unsubscribed", systemImage: "checkmark")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.ink3)
            } else if g.unsubscribe != nil {
                Button { Task { await unsubscribe(g) } } label: {
                    if working.contains(g.address) { ProgressView().controlSize(.mini) } else { Text("Unsubscribe") }
                }
                .buttonStyle(RowTextAction(strong: true))
            }
            Button("Keep in Inbox") { model.setRule(.inbox, for: g.address) }
                .buttonStyle(RowTextAction())
            Button("Issues only…") { keepIssues = g }
                .buttonStyle(RowTextAction())
                .help("Keep only issues like this one; promos stay in Noise")
            Button("Block") { model.setRule(.block, for: g.address) }
                .buttonStyle(RowTextAction())
        }
    }
    #endif

    @ViewBuilder private func menuItems(_ g: MailboxModel.SenderGroup) -> some View {
        if model.unsubscribed.contains(g.address) {
            Label("Unsubscribed", systemImage: "checkmark")
        } else if g.unsubscribe != nil {
            Button { Task { await unsubscribe(g) } } label: { Label("Unsubscribe", systemImage: "envelope.badge.minus") }
        }
        Button { model.setRule(.inbox, for: g.address) } label: { Label("Keep in Inbox", systemImage: "tray") }
        Button { keepIssues = g } label: { Label("Keep only issues like this…", systemImage: "line.3.horizontal.decrease") }
        Button(role: .destructive) { model.setRule(.block, for: g.address) } label: { Label("Block", systemImage: "nosign") }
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
            .background { if kind == .dark { AccentFill(radius: 8) } else { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.track) } }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Text action at the end of a one-line row (Mac): small, quiet, darkens on hover.
struct RowTextAction: ButtonStyle {
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        RowTextActionLabel(configuration: configuration, strong: strong)
    }
}

private struct RowTextActionLabel: View {
    let configuration: ButtonStyleConfiguration
    let strong: Bool
    @State private var hover = false
    var body: some View {
        configuration.label
            .font(.system(size: 12.5, weight: strong ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(strong || hover ? Palette.ink : Palette.ink2)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
            .onHover { hover = $0 }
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
                HStack(alignment: .firstTextBaseline) {
                    Text(people.count == 1 ? "1 new sender" : "\(people.count) new senders")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    Text("Where should they go?").font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                }
                ForEach(people.prefix(2)) { m in
                    VStack(alignment: .leading, spacing: 10) {
                        Button { onOpen(m) } label: {
                            ChoiceCardHeader(title: m.from.displayName, lines: [m.subject]) {
                                Avatar(address: m.from, size: 32)
                            }
                            .lineLimit(1)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        SenderChoice(inbox: { model.setRule(.inbox, for: m.from.address) },
                                     noise: { model.setRule(.noise, for: m.from.address) },
                                     block: { model.setRule(.block, for: m.from.address) })
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 8)
        }
    }
}


/// "Keep only issues like this": a short sheet that saves a sender + subject rule, so a newsletter's
/// issues go to Newsletters (or Inbox) while the promos it sends from the same address stay in Noise.
struct KeepIssuesSheet: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let address: String
    let name: String

    @State private var subject = ""
    @State private var toInbox = false
    @State private var moveExisting = true

    private var rule: MailRule {
        MailRule(name: "\(name): \(subject)", from: address,
                 subject: subject.trimmingCharacters(in: .whitespaces),
                 place: toInbox ? .inbox : .newsletters)
    }

    var body: some View {
        let count = subject.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : model.matchCount(rule)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Keep only issues like this").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.ink)
                Text("From \(name)").font(.system(size: 14)).foregroundStyle(Palette.ink2)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Subject contains").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.ink2)
                TextField("Issue", text: $subject)
                    .font(.system(size: 16, weight: .semibold))
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairlineStrong))
                    .autocorrectionDisabled()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Put them in").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.ink2)
                Picker("Put them in", selection: $toInbox) {
                    Text("Newsletters").tag(false)
                    Text("Inbox").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if count > 0 {
                Toggle(isOn: $moveExisting) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Also move the \(count) already here").font(.system(size: 15)).foregroundStyle(Palette.ink)
                        Text("Their promos stay in Noise").font(.system(size: 12)).foregroundStyle(Palette.ink2)
                    }
                }
                .tint(Palette.ink)
                .padding(12)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            Spacer(minLength: 0)
            Button {
                let r = rule
                model.saveRule(r)
                if moveExisting && count > 0 { model.applyRuleToExisting(r) }
                dismiss()
            } label: {
                Text("Keep issues").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .disabled(subject.trimmingCharacters(in: .whitespaces).isEmpty)
            Text("Saved as a rule. Change it any time in Settings › Rules.")
                .font(.system(size: 12)).foregroundStyle(Palette.ink2)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(20)
        #if os(macOS)
        .frame(width: 420, height: 480)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .background(AppBackground())
        .onAppear {
            if subject.isEmpty { subject = RuleSuggester.subjectKey(model.subjects(from: address)) }
        }
    }
}


/// Inbox · Noise · Block for a new sender: three labelled choices in one soft tray, Inbox raised as the usual answer.
struct SenderChoice: View {
    var inbox: () -> Void
    var noise: () -> Void
    var block: () -> Void

    var body: some View {
        ChoiceTray(choices: [
            .init(title: "Inbox", symbol: "tray", action: inbox),
            .init(title: "Noise", symbol: "line.3.horizontal", action: noise),
            .init(title: "Block", symbol: "nosign", action: block),
        ])
    }
}

/// The one header every choice card uses (New sender, Spam, Unsubscribe): a 32 pt round icon or avatar,
/// a semibold title and grey lines under it.
struct ChoiceCardHeader<Leading: View>: View {
    let title: String
    let lines: [String]
    @ViewBuilder var leading: Leading

    var body: some View {
        HStack(alignment: lines.count > 1 ? .top : .center, spacing: 10) {
            leading.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Palette.ink)
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

extension ChoiceCardHeader where Leading == ChoiceCardIcon {
    init(symbol: String, title: String, lines: [String]) {
        self.title = title
        self.lines = lines
        self.leading = ChoiceCardIcon(symbol: symbol)
    }
}

/// The round grey icon at the start of a choice card.
struct ChoiceCardIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .frame(width: 32, height: 32)
            .background(Palette.sunk, in: Circle())
            .accessibilityHidden(true)
    }
}

/// A grey tray of choices; the first is the suggested one, raised in white.
/// Used by the New sender, Spam and Unsubscribe cards so they all look alike.
struct ChoiceTray: View {
    struct Choice {
        let title: String
        let symbol: String
        let action: () -> Void
    }
    let choices: [Choice]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(choices.enumerated()), id: \.offset) { i, c in
                choice(c, raised: i == 0)
            }
        }
        .padding(3)
        .background(Palette.sunk, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func choice(_ c: Choice, raised: Bool) -> some View {
        Button(action: c.action) {
            Label(c.title, systemImage: c.symbol)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(raised ? Palette.ink : Color(hex: 0x2A3335))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background {
                    if raised {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white)
                            .shadow(color: Color(hex: 0x111617).opacity(0.12), radius: 1, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
