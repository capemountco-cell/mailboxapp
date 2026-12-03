import SwiftUI
import MailboxCore

/// The swipeable message list shared by iPhone, iPad and Mac.
struct MailList: View {
    @Environment(MailboxModel.self) private var model
    let messages: [MailMessage]
    let folder: MailFolder
    @Binding var selection: String?
    var onSnooze: (MailMessage) -> Void
    /// Mac: called after Archive/Trash from a row so the next email opens.
    var onArchived: () -> Void = {}
    @AppStorage(CompactList.key) private var compactSetting = true
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    private var selectionAccent: Color { Color(hex: BackgroundTheme.effective(themeRaw, premium: premium).selection) }
    /// Search for this text (BlackBerry's "Search sender / subject").
    var onSearch: (String) -> Void = { _ in }
    @State private var makeRule: MailMessage?
    /// iPhone: a no-reply email opened as a card you swipe away.
    @State private var notice: MailMessage?
    /// The inbox tab that's open, so the empty message fits it.
    var category: MailCategory? = nil

    /// BlackBerry-style dense one-line list (default on iPhone and Mac; Settings › Appearance).
    private var compact: Bool { compactSetting }

    /// Rows grouped by day ("Today", "Yesterday", "Earlier this week", then month).
    private var groups: [(title: String, items: [MailMessage])] {
        var out: [(String, [MailMessage])] = []
        for m in messages {
            let t = compact ? MailList.bandTitle(m.date) : MailList.dayTitle(m.date)
            if out.last?.0 == t { out[out.count - 1].1.append(m) } else { out.append((t, [m])) }
        }
        return out.map { (title: $0.0, items: $0.1) }
    }

    /// BlackBerry-style day band: "Today", "Yesterday", then "Fri, Nov 27" (year added when it isn't this year).
    static func bandTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        if cal.isDate(d, equalTo: Date(), toGranularity: .year) {
            return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    static func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day, days < 7 {
            return "Earlier this week"
        }
        return d.formatted(.dateTime.month(.wide).year())
    }

    var body: some View {
        list
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            // Pull to refresh lets go straight away: the only loading sign is the small one beside the title.
            .refreshable { Task { await model.refresh() } }
            .overlay {
                if messages.isEmpty { EmptyState(folder: folder, category: category).allowsHitTesting(false) }
            }
            .sheet(item: $makeRule) { MakeRuleSheet(message: $0).environment(model).dismissOnOutsideClick() }
            .overlay(alignment: .bottom) { CopiedCodeNote().padding(.bottom, 24) }
            #if os(iOS)
            .sheet(item: $notice) { m in
                NavigationStack {
                    MessageDetail(messageID: m.id, onSnooze: { s in
                        notice = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { onSnooze(s) }
                    }, onReply: { _, _ in })
                }
                .environment(model)
                .presentationDragIndicator(.visible)
            }
            #endif
    }

    @ViewBuilder private var list: some View {
        #if os(iOS)
        // Shorter rows than a typical mail app, so many more emails fit on screen.
        // On a solid white card, so the theme's colour never sits behind what you read.
        List { rows }
            .environment(\.defaultMinListRowHeight, compact ? 34 : 44)
            .environment(\.defaultMinListHeaderHeight, 24)
            .scrollContentBackground(.hidden)
            // Flat on the page, like Noise: no white panel, no frame, no gap above the first day.
            .listSectionSpacing(0)
            .contentMargins(.top, 0, for: .scrollContent)
        #else
        List { rows }
            .environment(\.defaultMinListRowHeight, compact ? 26 : 44)
            // The day band is the whole header: no taller system header with a gap under it.
            .environment(\.defaultMinListHeaderHeight, 24)
            // No blue system focus ring around the list or a row; the selected email has its own outline.
            .focusEffectDisabled()
        #endif
    }

    @AppStorage(PackagesSetting.key) private var showPackages = true
    @AppStorage(TapToCopyCodes.key) private var tapToCopy = false

    @ViewBuilder private var rows: some View {
        if folder == .inbox, showPackages, !model.shipments.isEmpty {
            PackagesCard(shipments: model.shipments)
                .padding(.vertical, 8)
                #if os(macOS)
                .padding(.horizontal, 6)
                #endif
                .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
        }
        ForEach(groups, id: \.title) { group in
            Section {
                rowsFor(group.items)
            } header: {
                // "Today" is where you act: full ink. The past steps back into grey.
                // Press and hold a date to clear everything on or before it (BlackBerry's "mark prior opened").
                // Centred band, like BlackBerry, in every list style.
                Text(group.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(group.title == "Today" ? Palette.ink : Palette.ink2)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .frame(height: 24)
                    // The band runs edge to edge. On the Mac the list insets its headers, so the
                    // band's fill and bottom line reach past that inset to both edges of the list.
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
                .contentShape(Rectangle())
                .contextMenu { priorMenu(group.items.first?.date) }
            }
            // The band draws its own lines; the system's line under a section header would double them.
            .listSectionSeparator(.hidden)
        }
    }

    @ViewBuilder private func rowsFor(_ items: [MailMessage]) -> some View {
            ForEach(items) { message in
                row(message)
                    .tag(message.id)
                    #if os(macOS)
                    .listRowInsets(compact ? EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
                                           : EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    #else
                    .listRowInsets(compact ? EdgeInsets(top: 0, leading: Metrics.gutter, bottom: 0, trailing: Metrics.gutter)
                                           : EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 20))
                    .listRowBackground(selection == message.id ? Palette.blue.opacity(0.09) : Color.clear)
                    .listRowSeparator(.hidden)
                    #endif
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingActions(message) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { trailingActions(message) }
                    .contextMenu { menu(message) }
            }
    }

    @ViewBuilder private func row(_ message: MailMessage) -> some View {
        #if os(iOS)
        // Hidden link: the row opens the email without the grey arrow on the right.
        if tapToCopy, let code = message.oneTapCode {
            // A code email: one tap copies the code, without opening it (press and hold to open).
            Button { CodeCopier.copy(code, from: message, model: model) } label: {
                if compact { CompactRow(message: message) } else { MessageRow(message: message) }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button { notice = message } label: { Label("Open email", systemImage: "envelope.open") }
            }
        } else if message.isNoReply && NoReplyCards.isOn {
            // No-reply notices open as a light card you swipe away, not a conversation.
            Button { notice = message } label: {
                if compact { CompactRow(message: message) } else { MessageRow(message: message) }
            }
            .buttonStyle(.plain)
        } else {
            ZStack {
                NavigationLink(value: message.id) { EmptyView() }.opacity(0)
                if compact { CompactRow(message: message) } else { MessageRow(message: message) }
            }
        }
        #else
        if compact {
            CompactRow(message: message, selected: selection == message.id)
                .padding(.horizontal, 8)
                .background {
                    if selection == message.id {
                        // White card, thin theme-coloured outline: clear contrast without a heavy colour block.
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(selectionAccent.opacity(0.8), lineWidth: 1))
                            .shadow(color: selectionAccent.opacity(0.18), radius: 4, y: 1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { selection = message.id }
        } else {
            MacMessageRow(message: message, selected: selection == message.id,
                          onArchive: { archiveFromRow(message) }, onLater: { message.folder == .later ? model.perform(.unsnooze, on: message) : onSnooze(message) })
                .onTapGesture { selection = message.id }
        }
        #endif
    }

    @ViewBuilder private func priorMenu(_ day: Date?) -> some View {
        if let day, folder != .trash {
            let n = model.onOrBefore(day, in: folder).count
            Section("\(n) email\(n == 1 ? "" : "s") on or before \(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))") {
                Button { model.bulk(.markRead, onOrBefore: day, in: folder) } label: { Label("Mark all as read", systemImage: "envelope.open") }
                if folder != .archive {
                    Button { model.bulk(.archive, onOrBefore: day, in: folder) } label: { Label("Archive all", systemImage: "archivebox") }
                }
                Button(role: .destructive) { model.bulk(.trash, onOrBefore: day, in: folder) } label: { Label("Move all to Trash", systemImage: "trash") }
            }
        }
    }

    @ViewBuilder private func leadingActions(_ m: MailMessage) -> some View {
        switch folder {
        case .spam:
            Button { model.perform(.notSpam, on: m) } label: { Label("Not Spam", systemImage: "tray.fill") }
                .tint(Palette.blue)
        case .later:
            Button { model.perform(.unsnooze, on: m) } label: { Label("Inbox", systemImage: "tray.fill") }
                .tint(Palette.blue)
        case .archive, .noise:
            Button { model.perform(.toInbox, on: m) } label: { Label("Inbox", systemImage: "tray.fill") }
                .tint(Palette.blue)
        default:
            Button { model.perform(.archive, on: m) } label: { Label("Archive", systemImage: "checkmark") }
                .tint(Palette.archive)
            Button(role: .destructive) { model.perform(.trash, on: m) } label: { Label("Trash", systemImage: "trash.fill") }
                .tint(Palette.trash)
        }
    }

    @ViewBuilder private func trailingActions(_ m: MailMessage) -> some View {
        if folder == .later {
            // Already in Later: the choice is to take it back out, not to snooze it again.
            Button { model.perform(.unsnooze, on: m) } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .tint(Palette.snooze)
            Button { model.perform(.toNoise, on: m) } label: { Label("Noise", systemImage: "tray.2.fill") }
                .tint(Palette.list)
        } else if folder == .inbox {
            Button { onSnooze(m) } label: { Label("Later", systemImage: "clock.fill") }
                .tint(Palette.snooze)
            Button { model.perform(.toNoise, on: m) } label: { Label("Noise", systemImage: "tray.2.fill") }
                .tint(Palette.list)
        } else if folder != .spam {
            Button { onSnooze(m) } label: { Label("Later", systemImage: "clock.fill") }
                .tint(Palette.snooze)
            Button { model.perform(.spam, on: m) } label: { Label("Spam", systemImage: "flag.fill") }
                .tint(Palette.list)
        } else {
            Button(role: .destructive) { model.perform(.trash, on: m) } label: { Label("Trash", systemImage: "trash.fill") }
                .tint(Palette.trash)
        }
    }

    @ViewBuilder private func menu(_ m: MailMessage) -> some View {
        // BlackBerry's one long menu: everything you can do, most used first.
        Button { model.markRead(m, !m.isRead) } label: {
            Label(m.isRead ? "Mark unopened" : "Mark opened", systemImage: m.isRead ? "envelope.badge" : "envelope.open")
        }
        if folder != .trash {
            Button { model.bulk(.markRead, onOrBefore: m.date, in: folder) } label: { Label("Mark prior opened", systemImage: "envelope.open.badge.clock") }
        }
        Divider()
        Button { onSearch(m.from.address) } label: { Label("Search sender", systemImage: "person.crop.circle.badge.magnifyingglass") }
        if !m.subject.isEmpty {
            Button { onSearch(m.subject) } label: { Label("Search subject", systemImage: "text.magnifyingglass") }
        }
        Button { makeRule = m } label: { Label("Make a rule…", systemImage: "line.3.horizontal.decrease.circle") }
        Divider()
        Button { model.perform(.archive, on: m) } label: { Label("Archive", systemImage: "checkmark.circle") }
        Button { onSnooze(m) } label: { Label("Snooze…", systemImage: "clock") }
        Button { model.toggleFlag(m) } label: { Label(m.isFlagged ? "Unstar" : "Star", systemImage: "star") }
        Divider()
        Menu {
            Button { model.setRule(.inbox, for: m.from.address) } label: { Label("Always put in Inbox", systemImage: "tray") }
            Button { model.setRule(.noise, for: m.from.address) } label: { Label("Always send to Noise", systemImage: "tray.2") }
            Button(role: .destructive) { model.setRule(.block, for: m.from.address) } label: { Label("Block sender", systemImage: "hand.raised") }
        } label: { Label("Everything from \(m.from.displayName)…", systemImage: "person.crop.circle") }
        if m.folder == .spam {
            Button { model.perform(.notSpam, on: m) } label: { Label("Not Spam", systemImage: "tray") }
        } else {
            Button { model.perform(.spam, on: m) } label: { Label("Spam — block sender", systemImage: "flag") }
        }
        Button(role: .destructive) { model.perform(.trash, on: m) } label: { Label("Delete", systemImage: "trash") }
        if folder != .trash {
            Button(role: .destructive) { model.bulk(.trash, onOrBefore: m.date, in: folder) } label: { Label("Delete prior", systemImage: "trash.slash") }
        }
    }
    private func archiveFromRow(_ m: MailMessage) {
        let wasOpen = selection == m.id
        model.perform(folder == .spam ? .notSpam : (folder == .archive || folder == .noise ? .toInbox : .archive), on: m)
        if wasOpen { onArchived() }
    }
}

/// Category chips above the inbox.
struct CategoryBar: View {
    @Environment(MailboxModel.self) private var model
    @Binding var category: MailCategory?

    /// Quiet text tabs with an underline (same as the Mac), instead of heavy chips.
    var body: some View {
        // Four short tabs, centred (they always fit on one line).
        // Four short tabs, centred.
        HStack(spacing: 26) {
            tab("All", selected: category == nil) { category = nil }
            ForEach([MailCategory.important, .alert, .everyday], id: \.self) { c in
                tab(c.shortTitle, selected: category == c) { category = (category == c ? nil : c) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metrics.gutter)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .sensoryFeedback(.selection, trigger: category)
    }

    private func tab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.ink : Palette.ink2)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) {
                    (selected ? AnyView(AccentFill(radius: 1)) : AnyView(Color.clear)).frame(height: 2)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
