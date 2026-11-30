import SwiftUI
import AppKit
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

/// Quick filters above the list.
enum ListFilter: Hashable, CaseIterable {
    case all, unread, important, money, files

    var title: String {
        switch self {
        case .all: return "All"
        case .unread: return "Unread"
        case .important: return "Important"
        case .money: return "Alerts"
        case .files: return "Files"
        }
    }

    func keeps(_ m: MailMessage) -> Bool {
        switch self {
        case .all: return true
        case .unread: return !m.isRead
        case .important: return m.category == .important
        case .money: return m.category == .alert
        case .files: return m.hasAttachments
        }
    }
}

/// The Mac window (redesign). Places sit in one centred band at the top — big targets,
/// one short move away (Fitts's law). Below, one sheet: the list and the open email.
struct MacRootView: View {
    @Environment(MailboxModel.self) private var model
    @State private var place: SidebarItem = .folder(.inbox)
    @State private var filter: ListFilter = .all
    @State private var selection: String?
    @State private var selectedIndex = 0
    @State private var search = ""
    @State private var snoozing: MailMessage?
    @State private var draft: ComposeDraft?
    @State private var showMore = false
    @State private var showAddAccount = false
    @State private var showPlans = false
    @State private var showAccountPanel = false
    @FocusState private var searchFocused: Bool

    private let tabs: [MailFolder] = [.inbox, .later, .noise, .archive, .sent]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            topBar
            ZStack(alignment: .top) {
            HStack(spacing: 0) {
                listColumn
                    .frame(minWidth: 380, idealWidth: 460, maxWidth: 520)
                Rectangle().fill(Palette.hairline).frame(width: 1)
                detailColumn
                    .clipped()
                    .frame(minWidth: 440, maxWidth: .infinity)
            }
            .background(Color.white.opacity(0.6))
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.ink.opacity(0.12)))
            .shadow(color: Color(hex: 0x102828).opacity(0.14), radius: 30, y: 16)
            .padding([.horizontal, .bottom], 12)
            .blur(radius: showMore ? 3 : 0)
            .overlay {
                if showMore {
                    Color.black.opacity(0.06)
                        .padding([.horizontal, .bottom], 8)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { showMore = false } }
                }
            }
            if showMore {
                morePanel
                    .padding(.horizontal, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            }
        }
        .background(AppBackground())
        .background { blackBerryKeys }
        .onExitCommand { if showMore { withAnimation { showMore = false } } }
        .sheet(isPresented: $showPlans) { PlansSheet().environment(model).dismissOnOutsideClick() }
        .background(WindowDragEnabler())
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                UndoToast(action: toast) { model.undo() }
                    .frame(maxWidth: 460)
                    .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
        .sheet(item: $snoozing) { SnoozePicker(message: $0).environment(model).dismissOnOutsideClick() }
        .sheet(item: $draft) { ComposeView(draft: $0).environment(model).dismissOnOutsideClick() }
        .sheet(isPresented: $showAddAccount) { AddAccountView().environment(model).dismissOnOutsideClick() }
        .sheet(isPresented: $model.showNotificationPrimer) { NotificationPrimer().environment(model).dismissOnOutsideClick() }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxCompose)) { _ in draft = ComposeDraft(accountID: model.shownAccount?.id) }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxShowNoise)) { _ in place = .folder(.noise) }
        .onChange(of: place) { _, _ in selection = nil; search = ""; filter = .all }
        .onChange(of: selection) { _, id in
            if let id, let i = visibleMessages.firstIndex(where: { $0.id == id }) { selectedIndex = i }
        }
        .onAppear {
            model.requestNotificationsIfNeeded()
            model.loadDrafts()
            if draft == nil, let recovered = model.draftToRecover() { draft = recovered }
        }
    }

    // MARK: BlackBerry one-key shortcuts

    /// N next · P previous · T top · B bottom · C write · S search. Off while typing in search.
    @ViewBuilder private var blackBerryKeys: some View {
        let on = !searchFocused && draft == nil
        ZStack {
            Button("") { step(1) }.modifier(SingleKeyShortcut(key: "n", enabled: on))
            Button("") { step(-1) }.modifier(SingleKeyShortcut(key: "p", enabled: on))
            Button("") { selection = visibleMessages.first?.id }.modifier(SingleKeyShortcut(key: "t", enabled: on))
            Button("") { selection = visibleMessages.last?.id }.modifier(SingleKeyShortcut(key: "b", enabled: on))
            Button("") { draft = ComposeDraft(accountID: model.shownAccount?.id) }.modifier(SingleKeyShortcut(key: "c", enabled: on))
            Button("") { searchFocused = true }.modifier(SingleKeyShortcut(key: "s", enabled: on))
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// Move the open email up or down the list (opens the first one if none is open).
    private func step(_ delta: Int) {
        let list = visibleMessages
        guard !list.isEmpty else { return }
        guard let current = selection, let i = list.firstIndex(where: { $0.id == current }) else {
            selection = list.first?.id; return
        }
        selection = list[max(0, min(list.count - 1, i + delta))].id
    }

    // MARK: Top band

    private var topBar: some View {
        ZStack {
            HStack(spacing: 0) {
                HStack(spacing: 12) {
                    Color.clear.frame(width: 70, height: 1) // window buttons
                    // Write sits first, where the eye starts (also C or ⌘N).
                    Button { draft = ComposeDraft(accountID: model.shownAccount?.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .semibold))
                            Text("Write")
                            Text("C").font(.system(size: 11)).foregroundStyle(Color(hex: 0xB9C2C3))
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help("Write a new email (C or ⌘N)")
                    .accessibilityLabel("Write a new email")
                }
                Spacer()
                accountMenu
            }
            tabBar
        }
        .padding(.horizontal, 16)
        .frame(height: 68)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.self) { f in
                tab(.folder(f), count: tabCount(f), highlightCount: f == .inbox)
            }
            moreButton
        }
    }

    private func tabCount(_ f: MailFolder) -> Int {
        switch f {
        case .inbox, .noise: return model.count(f)
        case .later: return model.count(.later, unreadOnly: false)
        default: return 0
        }
    }

    private func tab(_ item: SidebarItem, count: Int, highlightCount: Bool) -> some View {
        let selected = place == item
        return Button { place = item } label: {
            HStack(spacing: 7) {
                Text(item.title)
                    .font(.system(size: 14.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Palette.ink : Color(hex: 0x4A4950))
                if count > 0 {
                    if highlightCount {
                        Text("\(count)")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 18)
                            .background(Palette.blue, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Text("\(count)").font(.system(size: 12)).foregroundStyle(Palette.ink2)
                    }
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.paper)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairlineStrong))
                        .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var moreSelected: Bool {
        switch place {
        case .folder(let f): return !tabs.contains(f)
        default: return true
        }
    }

    private var moreButton: some View {
        Button { withAnimation(.easeOut(duration: 0.18)) { showMore.toggle() } } label: {
            HStack(spacing: 6) {
                Text(moreSelected ? place.title : "More")
                    .font(.system(size: 14.5, weight: moreSelected ? .semibold : .medium))
                    .foregroundStyle(moreSelected ? Palette.ink : Color(hex: 0x4A4950))
                Image(systemName: showMore ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.ink2)
            }
            .padding(.horizontal, 16)
            .frame(height: 42)
            .background {
                if moreSelected || showMore {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.paper)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairlineStrong))
                }
            }
            .overlay(alignment: .topTrailing) {
                if !model.drafts.isEmpty && !moreSelected {
                    Circle().fill(Color(hex: 0xE8742A)).frame(width: 7, height: 7).offset(x: -6, y: 8)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One wide panel under the top band (like Mr Clean's menus): big rows, three columns.
    private var morePanel: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 2) {
                panelHeader("Folders")
                panelRow(.drafts, symbol: "pencil.line", tint: Palette.ink, count: model.drafts.count)
                panelRow(.folder(.spam), symbol: "xmark.shield", tint: Palette.ink, count: model.count(.spam))
                panelRow(.folder(.trash), symbol: "trash", tint: Palette.ink, count: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .staggered(0)
            VStack(alignment: .leading, spacing: 2) {
                panelHeader("Sorted for you")
                panelRow(.category(.important), symbol: "star", tint: Palette.trash, count: model.count(.inbox, category: .important))
                panelRow(.category(.alert), symbol: "creditcard", tint: Palette.archive, count: model.count(.inbox, category: .alert))
                panelRow(.category(.everyday), symbol: "person.2", tint: Palette.blue, count: model.count(.inbox, category: .everyday))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .staggered(1)
            VStack(alignment: .leading, spacing: 10) {
                panelHeader("Your plan")
                planCard
                HStack(spacing: 8) {
                    SettingsLink {
                        Label("Settings", systemImage: "gearshape")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button { showMore = false; showAddAccount = true } label: {
                        Label("Add account", systemImage: "plus")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .staggered(2)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 26)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairline))
        .shadow(color: .black.opacity(0.10), radius: 20, y: 12)
    }

    private var planCard: some View {
        let used = min(model.summariesThisMonth, model.freeSummaryLimit)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.isPremium ? "Premium" : "Free").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                Spacer()
                Text(model.isPremium ? "Unlimited summaries" : "\(used) of \(model.freeSummaryLimit) summaries").font(.system(size: 13)).foregroundStyle(Palette.ink2)
            }
            if !model.isPremium { UsageBar(fraction: Double(used) / Double(model.freeSummaryLimit)) }
            Button { showMore = false; showPlans = true } label: {
                Text(model.isPremium ? "Your plan" : "Upgrade — from $0.99/month")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Palette.ink, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func panelHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Palette.ink2)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
    }

    private func panelRow(_ item: SidebarItem, symbol: String, tint: Color, count: Int) -> some View {
        let selected = place == item
        return Button { place = item; withAnimation(.easeOut(duration: 0.15)) { showMore = false } } label: {
            HStack(spacing: 12) {
                AppSymbol(symbol: symbol, size: 15)
                    .foregroundStyle(tint)
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 15, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 4)
                if count > 0 { Text("\(count)").font(.system(size: 13)).foregroundStyle(Palette.ink2) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(selected ? Palette.sunk : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Switch between All accounts and one account at a time. The list, counts and new emails follow it.
    private var accountMenu: some View {
        Button { showAccountPanel.toggle() } label: {
            HStack(spacing: 8) {
                Text(accountInitial)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(model.shownAccount.map { AccountColor.of($0) } ?? Palette.ink, in: Circle())
                Text(accountTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if !model.isPremium {
                    UsageRing(fraction: usageFraction)
                }
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.ink2)
            }
            .padding(.leading, 6)
            .padding(.trailing, 10)
            .frame(height: 38)
            .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .help(model.isPremium ? "Accounts and plan" : "Accounts and plan · \(usedSummaries) of \(model.freeSummaryLimit) free summaries used")
        .popover(isPresented: $showAccountPanel, arrowEdge: .bottom) { accountPanel }
    }

    /// Accounts, plan usage, add an account and settings — one small panel.
    private var accountPanel: some View {
        VStack(alignment: .leading, spacing: 2) {
            if model.accounts.count > 1 {
                accountChoice(nil, title: "All accounts")
            }
            ForEach(model.accounts) { a in accountChoice(a.id, title: a.email) }
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 6)
            Button { showAccountPanel = false; showPlans = true } label: {
                HStack(spacing: 10) {
                    if model.isPremium {
                        Image(systemName: "checkmark.seal").foregroundStyle(Palette.blue).frame(width: 18)
                        Text("Premium").foregroundStyle(Palette.ink)
                    } else {
                        UsageRing(fraction: usageFraction, size: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Free plan").foregroundStyle(Palette.ink)
                            Text("\(usedSummaries) of \(model.freeSummaryLimit) summaries this month")
                                .font(.system(size: 11.5)).foregroundStyle(Palette.ink2)
                        }
                        Spacer(minLength: 8)
                        Text("Upgrade").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.blue)
                    }
                }
                .font(.system(size: 13.5, weight: .medium))
                .padding(.horizontal, 10)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 6)
            panelLink("Add an account…", symbol: "plus") { showAccountPanel = false; showAddAccount = true }
            SettingsLink {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape").frame(width: 18)
                    Text("Settings…")
                    Spacer()
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .frame(width: 300)
    }

    private func panelLink(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 18)
                Text(title)
                Spacer()
            }
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func accountChoice(_ id: String?, title: String) -> some View {
        let n = model.newCount(account: id)
        let on = model.accountFilter == id || (id == nil && model.shownAccount == nil)
        return Button {
            model.accountFilter = id
            selection = nil
            showAccountPanel = false
        } label: {
            HStack(spacing: 10) {
                if let id, let a = model.accounts.first(where: { $0.id == id }) {
                    Circle().fill(AccountColor.of(a)).frame(width: 8, height: 8).frame(width: 18)
                } else {
                    Image(systemName: "tray.2").frame(width: 18)
                }
                Text(title).lineLimit(1)
                Spacer(minLength: 8)
                if n > 0 { Text("\(n) new").font(.system(size: 12)).foregroundStyle(Palette.ink2) }
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.blue) }
            }
            .font(.system(size: 13.5, weight: on ? .semibold : .medium))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background(on ? Palette.blue.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var usedSummaries: Int { min(model.summariesThisMonth, model.freeSummaryLimit) }
    private var usageFraction: CGFloat {
        model.freeSummaryLimit > 0 ? CGFloat(usedSummaries) / CGFloat(model.freeSummaryLimit) : 0
    }

    private var accountTitle: String {
        if let a = model.shownAccount { return a.email }
        return model.accounts.count > 1 ? "All accounts" : (model.accounts.first?.email ?? "Account")
    }

    private var accountInitial: String {
        if let a = model.shownAccount { return String(a.email.prefix(1)).uppercased() }
        return model.accounts.count > 1 ? "A" : String(model.accounts.first?.email.prefix(1) ?? "M").uppercased()
    }

    // MARK: List

    private var baseMessages: [MailMessage] {
        model.messages(in: place.folder, category: place.category, search: search)
    }

    private var visibleMessages: [MailMessage] {
        baseMessages.filter(filter.keeps)
    }

    private var showsFilters: Bool {
        switch place {
        case .drafts, .folder(.noise): return false
        default: return search.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private var listColumn: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                searchBox
                if showsFilters {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            ForEach(ListFilter.allCases, id: \.self) { f in
                                filterChip(f)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 4)

            if let problem = model.syncProblem {
                ProblemBanner(text: problem) { model.syncProblem = nil }
            }
            UsageBanner(onUpgrade: { showPlans = true })
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            if place == .folder(.inbox) && search.isEmpty && filter == .all {
                ScreenerStrip(onOpen: { selection = $0.id })
            }

            Group {
                if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                    SearchResultsView(text: search, onOpen: { selection = $0.id }, onSuggestion: { search = $0 })
                } else if place == .drafts {
                    DraftsListView(onOpen: { draft = $0 })
                } else if place == .folder(.noise) {
                    NoiseView(search: search, onOpen: { selection = $0.id }, onShowSpam: { place = .folder(.spam) })
                } else {
                    MailList(messages: visibleMessages, folder: place.folder, selection: $selection,
                             onSnooze: { snoozing = $0 }, onArchived: advance,
                             onSearch: { search = $0; searchFocused = false })
                }
            }
            .frame(maxHeight: .infinity)

        }
    }

    /// Quiet tabs: plain text; the active one sits on a soft tint (no heavy pills).
    private func filterChip(_ f: ListFilter) -> some View {
        let selected = filter == f
        let n = f == .unread ? baseMessages.filter { !$0.isRead }.count : 0
        return Button { filter = f } label: {
            HStack(spacing: 5) {
                Text(f.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.ink : Palette.ink2)
                if n > 0 {
                    Text("\(n)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.blue)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(selected ? Color.white.opacity(0.9) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(selected ? Palette.hairlineStrong : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var searchBox: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.ink2)
            TextField("Describe an email or file…", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(Palette.ink)
                .focused($searchFocused)
                .onExitCommand { search = ""; searchFocused = false }
            if search.isEmpty {
                Text("⌘K")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.ink2)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.hairlineStrong))
            } else {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.ink3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
            .strokeBorder(searchFocused ? Palette.blue : Palette.hairline, lineWidth: 1))
        .background {
            Button("") { searchFocused = true }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// Like Claude's account row: initial, name · plan, a thin usage bar on Free.
    /// The whole row opens the plans. No spam / kept-out counts here.

    /// After Archive (or Trash), open the next email so the pointer never has to go back to the list.
    private func advance() {
        let list = visibleMessages
        guard !list.isEmpty else { selection = nil; return }
        let i = min(selectedIndex, list.count - 1)
        selection = list[i].id
    }

    // MARK: Detail

    @ViewBuilder private var detailColumn: some View {
        if let selection {
            MessageDetail(messageID: selection, onSnooze: { snoozing = $0 }, onReply: reply,
                          onClose: advance, shortcutsEnabled: !searchFocused,
                          neighbors: visibleMessages.map(\.id), onNavigate: { self.selection = $0 })
                .id(selection)
                // Moving between emails crossfades instead of snapping.
                .transition(.opacity.animation(.easeOut(duration: 0.18)))
        } else {
            VStack(spacing: 14) {
                AppMark(size: 60)
                Text(visibleMessages.isEmpty ? "All clear" : "Pick an email to read")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.ink)
                Text("Hover an email to archive or snooze it right there.")
                    .foregroundStyle(Palette.ink2)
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

/// Lets the empty parts of the top band move the window (the title bar is hidden).
struct WindowDragEnabler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { view.window?.isMovableByWindowBackground = true }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
