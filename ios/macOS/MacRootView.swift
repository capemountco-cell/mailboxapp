import SwiftUI
import MailboxCore

enum SidebarItem: Hashable {
    case folder(MailFolder)
    case category(MailCategory)
    case drafts

    var folder: MailFolder {
        switch self {
        case .folder(let f): return f
        case .category, .drafts: return .inbox
        }
    }

    var category: MailCategory? {
        if case .category(let c) = self { return c }
        return nil
    }

    var title: String {
        switch self {
        case .folder(let f): return f.title
        case .category(let c): return c.title
        case .drafts: return "Drafts"
        }
    }
}

/// The Mac window, laid out like the design: a sand sidebar, then one paper sheet holding
/// the email list and the open email side by side.
struct MacRootView: View {
    @Environment(MailboxModel.self) private var model
    @State private var sidebar: SidebarItem = .folder(.inbox)
    @State private var selection: String?
    @State private var search = ""
    @State private var snoozing: MailMessage?
    @State private var draft: ComposeDraft?
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            sidebarColumn
                .frame(width: 236)
            HStack(spacing: 0) {
                listColumn
                    .frame(minWidth: 360, idealWidth: 420, maxWidth: 480)
                Rectangle().fill(Palette.hairline).frame(width: 1)
                detailColumn
                    .frame(minWidth: 420, maxWidth: .infinity)
            }
            .background(Palette.paper)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
            .padding([.top, .bottom, .trailing], 8)
        }
        .background(Palette.chrome)
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                UndoToast(action: toast) { model.undo() }
                    .frame(maxWidth: 460)
                    .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
        .sheet(item: $snoozing) { SnoozePicker(message: $0).environment(model) }
        .sheet(item: $draft) { ComposeView(draft: $0).environment(model) }
        .sheet(isPresented: $model.showNotificationPrimer) { NotificationPrimer().environment(model) }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxCompose)) { _ in draft = ComposeDraft() }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxShowNoise)) { _ in sidebar = .folder(.noise) }
        .onChange(of: sidebar) { _, _ in selection = nil; search = "" }
        .onAppear {
            model.requestNotificationsIfNeeded()
            model.loadDrafts()
            if draft == nil, let recovered = model.draftToRecover() { draft = recovered }
        }
    }

    // MARK: Sidebar

    private var sidebarColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppMark(size: 28)
                Text("Mailbox").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                Spacer()
                Button { draft = ComposeDraft() } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.cream)
                        .frame(width: 34, height: 34)
                        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("New email (⌘N)")
                .accessibilityLabel("New email")
            }
            .padding(.horizontal, 14)
            .padding(.top, 44) // room for the window buttons
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    folderRow(.folder(.inbox), symbol: "tray", count: model.count(.inbox))
                    folderRow(.folder(.later), symbol: "clock", tint: Palette.snoozeInk, count: model.count(.later, unreadOnly: false))
                    folderRow(.folder(.noise), symbol: "tray.2", tint: Palette.list, count: model.count(.noise))
                    folderRow(.folder(.archive), symbol: "checkmark", tint: Palette.archive, count: 0)
                    folderRow(.folder(.spam), symbol: "xmark.shield", tint: Palette.list, count: model.count(.spam))
                    folderRow(.drafts, symbol: "doc.text", count: model.drafts.count)
                    folderRow(.folder(.sent), symbol: "paperplane", count: 0)

                    Text("SORTED FOR YOU")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(Palette.ink2)
                        .padding(.horizontal, 12)
                        .padding(.top, 22)
                        .padding(.bottom, 6)
                    ForEach([MailCategory.important, .alert, .everyday], id: \.self) { c in
                        categoryRow(c)
                    }
                }
                .padding(.horizontal, 8)
            }

            Spacer(minLength: 0)
            statusCard
                .padding(8)
        }
    }

    private func folderRow(_ item: SidebarItem, symbol: String, tint: Color = Palette.ink, count: Int) -> some View {
        let selected = sidebar == item
        return Button { sidebar = item } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? Palette.cream : tint)
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.cream : Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? Palette.cream : Palette.ink2)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 26, minHeight: 22)
                        .background(selected ? Color.white.opacity(0.16) : Palette.paper,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(selected ? .clear : Palette.hairline))
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(selected ? Palette.ink : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func categoryRow(_ c: MailCategory) -> some View {
        let item = SidebarItem.category(c)
        let selected = sidebar == item
        let count = model.count(.inbox, category: c)
        return Button { sidebar = item } label: {
            HStack(spacing: 12) {
                Circle().fill(Palette.color(for: c)).frame(width: 8, height: 8)
                    .frame(width: 20)
                Text(c.title)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink2)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(selected ? Palette.track : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var statusCard: some View {
        let spamToday = model.messages(in: .spam).filter { Calendar.current.isDateInToday($0.date) }.count
        return TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.archive)
                VStack(alignment: .leading, spacing: 1) {
                    Text(spamToday == 1 ? "1 spam blocked today" : "\(spamToday) spam blocked today")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Text(checkedText(now: context.date))
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
        }
    }

    private func checkedText(now: Date) -> String {
        if model.isSyncing { return "Checking now…" }
        guard let last = model.lastSync else { return "Not checked yet" }
        let minutes = Int(now.timeIntervalSince(last) / 60)
        if minutes < 1 { return "Checked just now" }
        if minutes < 60 { return "Checked \(minutes) min ago" }
        return "Checked " + last.formatted(date: .omitted, time: .shortened)
    }

    // MARK: List

    private var listColumn: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(eyebrow)
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.8)
                        .foregroundStyle(Palette.ink2)
                    Text(sidebar.title)
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(Palette.ink)
                }
                Spacer()
                Button { Task { await model.refresh() } } label: {
                    Group {
                        if model.isSyncing { ProgressView().controlSize(.small) }
                        else { Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .medium)) }
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(width: 34, height: 34)
                    .background(Palette.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.hairlineStrong))
                }
                .buttonStyle(.plain)
                .help("Check for new mail")
                .accessibilityLabel("Check for new mail")
            }
            .padding(.horizontal, 16)
            .padding(.top, 22)

            searchBox
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)

            if let problem = model.syncProblem {
                ProblemBanner(text: problem) { model.syncProblem = nil }
            }
            if sidebar.folder == .inbox && sidebar.category == nil && search.isEmpty {
                ScreenerStrip(onOpen: { selection = $0.id })
            }

            Group {
                if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                    SearchResultsView(text: search, onOpen: { selection = $0.id }, onSuggestion: { search = $0 })
                } else if sidebar == .drafts {
                    DraftsListView(onOpen: { draft = $0 })
                } else if sidebar == .folder(.noise) {
                    NoiseView(search: search, onOpen: { selection = $0.id }, onShowSpam: { sidebar = .folder(.spam) })
                } else {
                    MailList(messages: model.messages(in: sidebar.folder, category: sidebar.category, search: search),
                             folder: sidebar.folder, selection: $selection, onSnooze: { snoozing = $0 })
                }
            }
            .frame(maxHeight: .infinity)

            shortcutHints
        }
    }

    private var eyebrow: String {
        let day = Date().formatted(.dateTime.weekday(.wide)).uppercased()
        let n: Int
        switch sidebar {
        case .folder(let f): n = model.count(f, unreadOnly: f == .inbox || f == .noise || f == .spam)
        case .category(let c): n = model.count(.inbox, category: c)
        case .drafts: n = model.drafts.count
        }
        guard n > 0 else { return day }
        let noun: String
        switch sidebar {
        case .folder(.inbox), .folder(.noise), .folder(.spam): noun = "unread"
        case .category(let c): noun = c.shortTitle.lowercased()
        default: noun = n == 1 ? "email" : "emails"
        }
        return "\(day) · \(n) \(noun)".uppercased()
    }

    private var searchBox: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.ink2)
            TextField("Describe an email or file…", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink)
                .focused($searchFocused)
                .onExitCommand { search = ""; searchFocused = false }
            if search.isEmpty {
                Text("⌘K")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.hairlineStrong))
            } else {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.ink3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(searchFocused ? Palette.ink : Palette.hairlineStrong, lineWidth: searchFocused ? 1.5 : 1))
        .background {
            Button("") { searchFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var shortcutHints: some View {
        HStack(spacing: 16) {
            hint("E", "Archive")
            hint("L", "Later")
            hint("R", "Reply")
            hint("⌫", "Trash")
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private func hint(_ key: String, _ action: String) -> some View {
        HStack(spacing: 4) {
            Text(key).font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink)
            Text(action).font(.system(size: 12)).foregroundStyle(Palette.ink2)
        }
    }

    // MARK: Detail

    @ViewBuilder private var detailColumn: some View {
        if let selection {
            MessageDetail(messageID: selection, onSnooze: { snoozing = $0 }, onReply: reply,
                          onClose: { self.selection = nil }, shortcutsEnabled: !searchFocused)
                .id(selection)
        } else {
            VStack(spacing: 14) {
                AppMark(size: 64)
                Text("Pick an email to read")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.ink)
                Text("Swipe on your trackpad to archive or snooze.").foregroundStyle(Palette.ink2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func reply(_ message: MailMessage, _ quick: String?) {
        Task {
            let body = await model.body(for: message)
            draft = ComposeDraft.reply(to: message, quick: quick, quoted: body.plainText)
        }
    }
}
