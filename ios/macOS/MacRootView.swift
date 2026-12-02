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
        case .category(let c): return c.shortTitle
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
    @Environment(\.scenePhase) private var undoScenePhase
    @Environment(\.openSettings) private var openSettings
    @AppStorage(OfflineLine.key) private var showOffline = false
    @State private var place: SidebarItem = .folder(.inbox)
    @State private var filter: ListFilter = .all
    @State private var selection: String?
    @State private var selectedIndex = 0
    @Namespace private var placePillNS
    @State private var search = ""
    @State private var snoozing: MailMessage?
    @State private var draft: ComposeDraft?
    @State private var showMore = false
    /// The More menu opens and closes on one smooth ease, like apple.com — no spring, no bounce.
    static let menuMotion = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.34)
    @State private var showAddAccount = false
    @State private var showPlans = false
    @State private var showAccountPanel = false
    @FocusState private var searchFocused: Bool

    /// Later · Inbox · Sent sit in the bar (Inbox in the middle of the window); Noise and Archive live in More.
    private let tabs: [MailFolder] = [.later, .inbox, .sent]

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
            .blur(radius: showMore ? 14 : 0)
            .overlay {
                if showMore {
                    Color.white.opacity(0.25)
                        .padding([.horizontal, .bottom], 8)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(Self.menuMotion) { showMore = false } }
                }
            }
            if showMore {
                morePanel
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
            }
            .clipped() // the menu slides out from under the top bar
        }
        .background(AppBackground())
        .modifier(ClickAwayUnfocus())
        .background { blackBerryKeys }
        .onExitCommand { if showMore { withAnimation(Self.menuMotion) { showMore = false } } }
        .sheet(isPresented: $showPlans) { PlansSheet().environment(model).dismissOnOutsideClick() }
        .background(WindowDragEnabler())
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if let queued = model.queuedSend {
                UndoSendBar(item: queued) { model.undoSend() }
                    .frame(maxWidth: 460)
                    .padding(.bottom, 16)
            } else if let toast = model.toast {
                UndoToast(action: toast) { model.undo() }
                    .frame(maxWidth: 460)
                    .padding(.bottom, 16)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
        .sheet(item: $snoozing) { SnoozePicker(message: $0).environment(model).dismissOnOutsideClick() }
        // Single-key shortcuts (E, Delete, N…) are off while typing in the panel.
        .environment(\.shortcutsSuspended, draft != nil || model.reopenedDraft != nil)
        // New email opens in Mailbox's own panel (12 pt corners), not a system sheet.
        .macPanel(item: $draft) { ComposeView(draft: $0).environment(model) }
        .macPanel(item: Binding(get: { model.reopenedDraft }, set: { model.reopenedDraft = $0 })) { r in
            ComposeView(draft: r.draft, notice: r.note).environment(model)
        }
        .onChange(of: undoScenePhase) { _, phase in
            // Leaving the app: an email waiting out its undo seconds goes now, so it's never stuck.
            if phase == .background { model.sendQueuedNow() }
        }
        .sheet(isPresented: $showAddAccount) { AddAccountView().environment(model).dismissOnOutsideClick() }
        .sheet(isPresented: $model.showNotificationPrimer) { NotificationPrimer().environment(model).dismissOnOutsideClick() }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxCompose)) { _ in draft = ComposeDraft(accountID: model.shownAccount?.id) }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxShowNoise)) { _ in place = .folder(.noise) }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxOpenMessage)) { note in
            guard let id = note.object as? String, let m = model.message(id: id) else { return }
            let target = SidebarItem.folder(m.folder == .later ? .later : .inbox)
            if place != target { place = target }
            // Select after the place change has cleared the old selection.
            DispatchQueue.main.async { selection = id }
        }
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

    /// N next · P previous · T top · B bottom · S search. Off while typing in search. (New email is ⌘N, from the menu.)
    @ViewBuilder private var blackBerryKeys: some View {
        let on = !searchFocused && draft == nil && model.reopenedDraft == nil
        ZStack {
            Button("") { step(1) }.modifier(SingleKeyShortcut(key: "n", enabled: on))
            Button("") { step(-1) }.modifier(SingleKeyShortcut(key: "p", enabled: on))
            Button("") { selection = visibleMessages.first?.id }.modifier(SingleKeyShortcut(key: "t", enabled: on))
            Button("") { selection = visibleMessages.last?.id }.modifier(SingleKeyShortcut(key: "b", enabled: on))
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
                    // Write sits first, where the eye starts (⌘N).
                    Button { showMore = false; draft = ComposeDraft(accountID: model.shownAccount?.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .semibold))
                            Text("Write")
                            KeyCap("⌘N")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(height: Self.barControlHeight)
                        // Outlined, not filled, so it doesn't compete with the Inbox pill in the middle.
                        .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairlineStrong, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help("Write a new email (⌘N)")
                    .accessibilityLabel("Write a new email")
                }
                Spacer()
                UpdatePill()
                    .padding(.trailing, 10)
                accountMenu
                    .simultaneousGesture(TapGesture().onEnded { if showMore { withAnimation(Self.menuMotion) { showMore = false } } })
            }
            tabBar
        }
        .padding(.horizontal, 16)
        .frame(height: Self.barHeight)
        // The red/yellow/green window buttons sit on the bar's centre line, level with Write and the tabs.
        .background(TrafficLightAligner(barHeight: Self.barHeight))
        // When More is open the bar turns the same white as the menu, so the two read as one sheet.
        .background(showMore ? Self.menuWhite : Color.clear)
        .animation(Self.menuMotion, value: showMore)
    }

    static let menuWhite = Color(hex: 0xFAFAF9)
    static let barHeight: CGFloat = 60
    /// Write, the tab pill and the account button share one height, so the bar reads as one line.
    static let barControlHeight: CGFloat = 34

    private var tabBar: some View {
        // Inbox is pinned to the exact centre of the window: Later fills in to its left,
        // Sent and More to its right.
        HStack(spacing: 2) {
            HStack(spacing: 2) {
                Spacer(minLength: 0)
                tab(.folder(.later), count: tabCount(.later), highlightCount: false)
            }
            .frame(maxWidth: .infinity)
            tab(.folder(.inbox), count: tabCount(.inbox), highlightCount: true)
            HStack(spacing: 2) {
                tab(.folder(.sent), count: tabCount(.sent), highlightCount: false)
                moreButton
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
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
        return Button { withAnimation(Self.menuMotion) { place = item; showMore = false } } label: {
            HStack(spacing: 7) {
                Text(item.title)
                    .font(.system(size: 14.5, weight: selected ? .semibold : .regular))
                if count > 0 {
                    if highlightCount {
                        // Inbox's count: a small chip, as on iPhone.
                        Text("\(min(count, 999))")
                            .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 18)
                            .background {
                                // On the active pill: a soft light chip. Elsewhere: the theme colour.
                                if selected { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.22)) }
                                else { AccentFill(radius: 6) }
                            }
                            .contentTransition(.numericText())
                    } else {
                        Text("\(count)")
                            .font(.system(size: 12.5).monospacedDigit())
                            .foregroundStyle(selected ? Palette.cream.opacity(0.8) : Palette.ink2)
                            .contentTransition(.numericText())
                    }
                }
            }
            // The place you're in is a dark pill with light text — the same as the iPhone's bottom bar.
            .foregroundStyle(selected ? Palette.cream : Color(hex: 0x3C4749))
            .padding(.horizontal, 14)
            .frame(height: Self.barControlHeight)
            .background {
                if selected {
                    AccentFill(radius: 8)
                        .matchedGeometryEffect(id: "macPlacePill", in: placePillNS)
                }
            }
            .frame(height: 42)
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
        Button { withAnimation(Self.menuMotion) { showMore.toggle() } } label: {
            HStack(spacing: 6) {
                Text(moreSelected ? place.title : "More")
                    .font(.system(size: 14.5, weight: moreSelected || showMore ? .semibold : .regular))
                    .foregroundStyle(moreSelected ? Palette.cream : (showMore ? Palette.ink : Color(hex: 0x3C4749)))
                Image(systemName: showMore ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(moreSelected ? Palette.cream.opacity(0.8) : Palette.ink2)
            }
            .padding(.horizontal, 14)
            .frame(height: Self.barControlHeight)
            .background {
                // A place picked from More gets the same dark pill as the other tabs.
                if moreSelected {
                    AccentFill(radius: 8)
                        .matchedGeometryEffect(id: "macPlacePill", in: placePillNS)
                }
            }
            .frame(height: 42)
            .overlay(alignment: .topTrailing) {
                if !model.drafts.isEmpty && !moreSelected {
                    AccentCircle().frame(width: 7, height: 7).offset(x: -6, y: 8) // unsent drafts: a dot in the theme colour
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One wide panel under the top band (like Mr Clean's menus): big rows, three columns.
    /// Like apple.com's menu: the page blurs away and plain words arrive one after another.
    /// Big links for places, a quieter column for the sorted views. No boxes or icons.
    private var morePanel: some View {
        // Three columns spread across the width: places · sorted views · your plan.
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Folders").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                    .padding(.bottom, 2).staggered(0)
                bigLink(.folder(.noise), count: model.count(.noise)).staggered(1)
                bigLink(.folder(.archive), count: 0).staggered(2)
                bigLink(.drafts, count: model.drafts.count).staggered(3)
                bigLink(.folder(.spam), count: model.count(.spam)).staggered(4)
                bigLink(.folder(.trash), count: 0).staggered(5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 14) {
                Text("Sorted for you").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                    .padding(.bottom, 2).staggered(1)
                bigLink(.category(.important), count: model.count(.inbox, category: .important)).staggered(2)
                bigLink(.category(.alert), count: model.count(.inbox, category: .alert)).staggered(3)
                bigLink(.category(.everyday), count: model.count(.inbox, category: .everyday)).staggered(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 14) {
                Text("Your plan").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                    .padding(.bottom, 2).staggered(2)
                planCard.staggered(3)
                HStack(spacing: 28) {
                    SettingsLink { Text("Settings").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink) }
                        .simultaneousGesture(TapGesture().onEnded { showMore = false })
                        .buttonStyle(.plain)
                    Button { showMore = false; if model.canAddAccount { showAddAccount = true } else { showPlans = true } } label: {
                        Text("Add account").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
                .staggered(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 64)
        .padding(.top, 28)
        .padding(.bottom, 36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.menuWhite)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .shadow(color: Color(hex: 0x102828).opacity(0.08), radius: 18, y: 12)
    }

    private func bigLink(_ item: SidebarItem, count: Int) -> some View {
        Button { place = item; withAnimation(Self.menuMotion) { showMore = false } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.title).font(.system(size: 22, weight: .semibold)).tracking(-0.3)
                if count > 0 { Text("\(count)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Palette.ink2) }
            }
            .foregroundStyle(place == item ? Palette.blue : Palette.ink)
            .frame(height: 30, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private func smallLink(_ item: SidebarItem, count: Int) -> some View {
        Button { place = item; withAnimation(Self.menuMotion) { showMore = false } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title).font(.system(size: 15, weight: .medium))
                if count > 0 { Text("\(count)").font(.system(size: 12.5).monospacedDigit()).foregroundStyle(Palette.ink2) }
            }
            .foregroundStyle(place == item ? Palette.blue : Palette.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var planCard: some View {
        let used = min(model.summariesThisMonth, model.freeSummaryLimit)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if !model.isPremium { UsageRing(fraction: usageFraction, size: 20) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.isPremium ? "Premium" : "Free plan").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(model.isPremium ? "Unlimited summaries" : "\(used) of \(model.freeSummaryLimit) summaries this month")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                }
            }
            Button { showMore = false; showPlans = true } label: {
                Text(model.isPremium ? "Manage plan" : "Upgrade — from $0.99/month")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(AccentFill(radius: 6))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
        }
        .padding(14)
        .frame(maxWidth: 320, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairline))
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
        return Button { place = item; withAnimation(Self.menuMotion) { showMore = false } } label: {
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
                // Usage ring first, then the account initial and the arrow.
                if !model.isPremium {
                    UsageRing(fraction: usageFraction)
                }
                AccountAvatar(account: model.shownAccount ?? (model.accounts.count == 1 ? model.accounts.first : nil),
                              size: 26, fallbackInitial: accountInitial)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.ink2)
            }
            .padding(.horizontal, 6)
            .frame(height: Self.barControlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .help(model.isPremium ? "\(accountTitle) · Accounts and plan" : "\(accountTitle) · \(usedSummaries) of \(model.freeSummaryLimit) free summaries used")
        .accessibilityLabel("\(accountTitle). Accounts and plan")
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
            ForEach(model.accountsElsewhere) { account in
                panelLink("Add \(account.email) from your other device", symbol: "arrow.triangle.2.circlepath") {
                    showAccountPanel = false
                    model.addAccountPrefill = account
                    if model.canAddAccount { showAddAccount = true } else { showPlans = true }
                }
            }
            panelLink(model.canAddAccount ? "Add an account…" : "Add an account… · Premium", symbol: "plus") {
                showAccountPanel = false
                if model.canAddAccount { showAddAccount = true } else { showPlans = true }
            }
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
                    AccountAvatar(account: a, size: 20)
                } else {
                    Image(systemName: "tray.2").frame(width: 20)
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

            if model.isOffline && showOffline {
                OfflineLine()
            }
            if let problem = model.syncProblem {
                ProblemBanner(problem: problem, fix: { model.syncProblem = nil; openSettings() },
                              dismiss: { withAnimation(.snappy) { model.syncProblem = nil } })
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
                             onSearch: { search = $0; searchFocused = false },
                             category: { if case .category(let c) = place { return c } else { return nil } }())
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
                KeyCap("⌘K")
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
        // Fully round: the only field shaped like this, so it reads as search.
        .background(Color.white.opacity(0.75), in: Capsule())
        .focusOutline(searchFocused, radius: 20)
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


/// Clicking anywhere outside a text box (search, To, Cc…) lets go of it, as in Mail and Safari.
/// Clicking into another box still focuses that box.
struct ClickAwayUnfocus: ViewModifier {
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                    guard let window = event.window,
                          let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
                          let field = editor.delegate as? NSView else { return event }
                    let point = field.convert(event.locationInWindow, from: nil)
                    if !field.bounds.contains(point) { window.makeFirstResponder(nil) }
                    return event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}

/// Moves the window's red/yellow/green buttons down so they're centred in the top bar,
/// instead of sitting high in the corner. Re-applied whenever the window resizes or changes.
struct TrafficLightAligner: NSViewRepresentable {
    let barHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let v = AlignerView()
        v.barHeight = barHeight
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        (v as? AlignerView)?.barHeight = barHeight
        (v as? AlignerView)?.align()
    }

    final class AlignerView: NSView {
        var barHeight: CGFloat = 60
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                         NSWindow.didExitFullScreenNotification, NSWindow.didBecomeKeyNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.align()
                })
            }
            DispatchQueue.main.async { self.align() }
        }

        func align() {
            guard let window, !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let container = close.superview?.superview else { return }
            // Make the title bar area as tall as our bar, then centre each button in it.
            var frame = container.frame
            frame.size.height = barHeight
            frame.origin.y = window.frame.height - barHeight
            container.frame = frame
            close.superview?.frame = container.bounds
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                guard let b = window.standardWindowButton(kind) else { continue }
                var f = b.frame
                f.origin.y = (barHeight - f.height) / 2
                b.setFrameOrigin(f.origin)
            }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
