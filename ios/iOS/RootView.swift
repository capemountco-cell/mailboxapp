import SwiftUI
import MailboxCore

struct RootView: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.scenePhase) private var undoScenePhase
    @State private var folder: MailFolder = .inbox
    /// Where you were before opening a place that isn't in the bottom bar (Spam, Archive…), for the back button.
    @State private var cameFrom: MailFolder?
    @State private var category: MailCategory?
    @State private var search = ""
    @State private var path: [String] = []
    @State private var snoozing: MailMessage?
    @State private var draft: ComposeDraft?
    @State private var showSettings = false
    @State private var showDrafts = false
    @State private var showMore = false
    @State private var showPlans = false
    @State private var searching = false
    @State private var showAddAccount = false
    /// The account menu, opened from the title: a panel that grows down out of the header.
    @State private var showAccounts = false
    @AppStorage(OfflineLine.key) private var showOffline = false
    @FocusState private var searchFocused: Bool
    /// +1 when moving right (Later → Inbox → Noise), -1 when moving left: the list slides that way.
    @State private var slideDir = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var placesNS

    /// Redesign: places live in a bottom bar, in thumb reach (Fitts's law). The top only informs.
    private let tabs: [MailFolder] = [.later, .inbox, .noise]

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                if folder == .inbox && !searching {
                    CategoryBar(category: $category)
                }
                VStack(spacing: 0) {
                    if model.isOffline && showOffline {
                        OfflineLine().padding(.top, 8)
                    }
                    if let days = ExpiryReminder.daysLeftIfSoon, !searching {
                        RenewLine(days: days).padding(.top, 6)
                    } else if let build = PhoneUpdate.shared.newerBuild, !searching {
                        PhoneUpdateLine(build: build).padding(.top, 6)
                    }
                    if let problem = model.syncProblem {
                        ProblemBanner(problem: problem, fix: { model.syncProblem = nil; showSettings = true },
                                      dismiss: { withAnimation(.snappy) { model.syncProblem = nil } })
                            .padding(.top, 12)
                    }
                    UsageBanner(onUpgrade: { showPlans = true })
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                    if folder == .inbox && search.isEmpty && !searching {
                        ScreenerStrip(onOpen: { path.append($0.id) }).padding(.top, 12)
                    }
                    if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                        SearchResultsView(text: search, onOpen: { path.append($0.id) }, onSuggestion: { search = $0 })
                    } else {
                        // Each place slides in from the side you moved towards, so you always know where you are.
                        Group {
                            if folder == .noise {
                                NoiseView(search: search, onOpen: { path.append($0.id) },
                                          onShowSpam: { withAnimation { cameFrom = .noise; folder = .spam } })
                            } else {
                                MailList(messages: model.messages(in: folder, category: folder == .inbox ? category : nil, search: search),
                                         folder: folder, selection: .constant(nil), onSnooze: { snoozing = $0 },
                                         onSearch: { text in
                                             search = text
                                             withAnimation(.easeOut(duration: 0.2)) { searching = true }
                                         },
                                         category: folder == .inbox ? category : nil)
                            }
                        }
                        .id(folder)
                        .transition(reduceMotion ? .opacity : .push(from: slideDir > 0 ? .trailing : .leading))
                        // While search is open and empty, the list dims like behind any sheet in the app,
                        // and a tap anywhere on it closes search.
                        .overlay {
                            if searching && search.isEmpty {
                                Color.black.opacity(0.22)
                                    .ignoresSafeArea()
                                    .contentShape(Rectangle())
                                    .onTapGesture { endSearch() }
                                    .accessibilityLabel("Close search")
                                    .accessibilityAddTraits(.isButton)
                                    .transition(.opacity)
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: searching)
                    }
                }
            }
            .background(AppBackground())
            .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                MessageDetail(messageID: id, onSnooze: { snoozing = $0 }, onReply: reply,
                              neighbors: currentIDs,
                              onNavigate: { next in if !path.isEmpty { path[path.count - 1] = next } })
            }
            .overlay(alignment: .bottom) {
                if let queued = model.queuedSend {
                    UndoSendBar(item: queued) { model.undoSend() }.padding(.bottom, 124)
                } else if let toast = model.toast {
                    UndoToast(action: toast) { model.undo() }.padding(.bottom, 124)
                }
            }
            .sensoryFeedback(.success, trigger: model.toast?.id)
        }
        .sheet(item: $snoozing) { SnoozePicker(message: $0).dismissOnOutsideClick() }
        .sheet(item: $draft) { ComposeView(draft: $0).dismissOnOutsideClick() }
        .sheet(item: Binding(get: { model.reopenedDraft }, set: { model.reopenedDraft = $0 })) { r in
            ComposeView(draft: r.draft, notice: r.note).dismissOnOutsideClick()
        }
        .onChange(of: undoScenePhase) { _, phase in
            // Leaving the app: an email waiting out its undo seconds goes now, so it's never stuck.
            if phase == .background { model.sendQueuedNow() }
            // Back in the app: see whether a newer Mailbox is out.
            if phase == .active {
                Task { await PhoneUpdate.shared.check() }
                ExpiryReminder.schedule()
            }
        }
        .task {
            ExpiryReminder.schedule()
            await PhoneUpdate.shared.check()
        }
        .sheet(isPresented: $showSettings) { NavigationStack { SettingsView().toolbar { doneButton } }.dismissOnOutsideClick() }
        .onReceive(NotificationCenter.default.publisher(for: .mailboxOpenMessage)) { note in
            // A tapped notification opens that email.
            if let id = note.object as? String, model.message(id: id) != nil { path = [id] }
        }
        .sheet(isPresented: $model.showNotificationPrimer) { NotificationPrimer().dismissOnOutsideClick() }
        .sheet(isPresented: $showPlans) { PlansSheet().dismissOnOutsideClick() }
        .sheet(isPresented: $showAddAccount) { AddAccountView().dismissOnOutsideClick() }
        .sheet(isPresented: $showMore) {
            MoreSheet(current: folder, onPick: { f in
                showMore = false
                withAnimation {
                    if tabs.contains(folder) { cameFrom = folder }
                    folder = f
                }
            }, onDrafts: {
                showMore = false
                Task { try? await Task.sleep(nanoseconds: 400_000_000); showDrafts = true }
            }, onSettings: {
                showMore = false
                Task { try? await Task.sleep(nanoseconds: 400_000_000); showSettings = true }
            })
            // Tall enough to show everything at once; drag up for more room.
            .sheetSize(MoreSheet.fittedHeight)
        }
        .sheet(isPresented: $showDrafts) {
            NavigationStack {
                DraftsListView(onOpen: { d in
                    showDrafts = false
                    Task { try? await Task.sleep(nanoseconds: 400_000_000); draft = d }
                })
                .navigationTitle("Drafts")
                // A small centred title, like the rest of the app, not a big iOS heading.
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showDrafts = false } } }
            }
        }
        .onAppear {
            model.loadDrafts()
            // If the app closed while you were writing, go straight back to that draft.
            if draft == nil, let recovered = model.draftToRecover() { draft = recovered }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
    }

    private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } }
    }

    /// Full-width page header: your initial (folders, plan, settings) top left, compose top right,
    /// then the date and a large title.
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if !tabs.contains(folder) {
                    // Spam, Archive, Sent or Trash: a clear way back to where you came from.
                    Button {
                        withAnimation { folder = cameFrom ?? .inbox; cameFrom = nil }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold))
                            Text((cameFrom ?? .inbox).title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                        }
                        .foregroundStyle(Palette.ink)
                        .padding(.leading, 8).padding(.trailing, 12)
                        .frame(height: 40)
                        .background(Palette.sunk, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to \((cameFrom ?? .inbox).title)")
                } else {
                Button { showMore = true } label: {
                    AccountAvatar(account: model.shownAccount ?? model.accounts.first, size: 34, fallbackInitial: accountInitial)
                        .overlay(alignment: .topTrailing) {
                            if !model.drafts.isEmpty {
                                AccentCircle().frame(width: 9, height: 9)
                                    .overlay(Circle().strokeBorder(Palette.paper, lineWidth: 1.5))
                            }
                        }
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.drafts.isEmpty ? "Folders, plan and settings" : "Folders, plan and settings, \(model.drafts.count) drafts")
                }
                Spacer()
                // BlackBerry-style centred title band: place, then account · how many new.
                // With more than one account, tap it to switch accounts.
                // Tap the title to switch accounts or add another one.
                Button { withAnimation(.snappy(duration: 0.28)) { showAccounts.toggle() } } label: {
                    titleBand
                }
                .buttonStyle(.plain)
                .accessibilityHint(showAccounts ? "Close the account menu" : "Switch accounts or add one")
                Spacer()
                Button { draft = ComposeDraft(accountID: model.shownAccount?.id) } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New email")
            }
            .frame(height: 48)
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.bottom, 6)
        // The account menu sits behind the header row and grows down from it, so the header itself
        // seems to open (like a site's top menu), with the rest of the screen dimmed.
        .background(alignment: .top) {
            if showAccounts {
                GeometryReader { g in
                    AccountFlyout(top: g.size.height,
                                  close: closeAccounts,
                                  addAccount: { account in
                                      closeAccounts()
                                      model.addAccountPrefill = account
                                      if model.canAddAccount { showAddAccount = true } else { showPlans = true }
                                  })
                }
                .transition(.opacity)
            }
        }
        .zIndex(1)
    }

    private func closeAccounts() {
        withAnimation(.snappy(duration: 0.24)) { showAccounts = false }
    }

    private var titleBand: some View {
        VStack(spacing: 1) {
            HStack(spacing: 5) {
                Text(folder.title).font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                if model.isSyncing { ProgressView().controlSize(.mini) }
            }
            HStack(spacing: 4) {
                Text(bandSubtitle)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(showAccounts ? 180 : 0))
            }
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.ink2)
                .lineLimit(1)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Just which account is showing; the down arrow says it opens the account menu.
    private var bandSubtitle: String {
        model.shownAccount?.email ?? (model.accounts.count == 1 ? (model.accounts.first?.email ?? "Add an account") : "All accounts")
    }

    private var currentIDs: [String] {
        model.messages(in: folder, category: folder == .inbox ? category : nil, search: search).map(\.id)
    }

    private var accountInitial: String {
        let a = model.shownAccount ?? model.accounts.first
        let name = (a?.displayName.isEmpty == false ? a?.displayName : a?.email) ?? "M"
        return String(name.prefix(1)).uppercased()
    }

    private var subtitle: String {
        let day = Date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        let unread = model.count(folder)
        return unread > 0 && folder != .later ? "\(day) · \(unread) unread" : day
    }

    private func endSearch() {
        search = ""
        searchFocused = false
        withAnimation(.easeOut(duration: 0.2)) { searching = false }
    }

    /// The bottom bar: a search field built in (like Safari's address bar), and below it just
    /// four places — Later · Inbox · Newsletters · Noise — with Inbox in the middle. Swipe left or right on
    /// the bar to move to the next place.
    private var tabBar: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(searching ? Palette.ink : Palette.ink2)
                    TextField("Search or describe an email", text: $search)
                        .font(.system(size: 16))
                        .foregroundStyle(Palette.ink)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        // A small grey clear button, like iOS search fields.
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(Palette.ink3)
                                .frame(width: 40, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, search.isEmpty ? 16 : 4)
                .frame(height: 48)
                // The same field open or closed (no ring, no colour change), and the app's only fully round
                // field, so it reads as search at a glance.
                .background(Palette.ink.opacity(0.05), in: Capsule())
                if searching {
                    Button { endSearch() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 48, height: 48)
                            .background(Palette.ink.opacity(0.06), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close search")
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            if !searching {
                placesRow.transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 12)
        // Docked edge to edge and under the home line, with no corners of its own:
        // the phone's rounded screen shapes it, so the curves never fight.
        .frame(maxWidth: .infinity)
        .background {
            ZStack(alignment: .top) {
                Rectangle().fill(.ultraThinMaterial)
                Color(hex: 0xFAFAF9).opacity(0.78)
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        // Swipe left or right anywhere on the bar (search field included) to switch places.
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    guard !searching,
                          abs(value.translation.width) > abs(value.translation.height),
                          abs(value.translation.width) > 40 else { return }
                    step(value.translation.width < 0 ? 1 : -1)
                }
        )
        .onChange(of: searchFocused) { _, focused in
            if focused { withAnimation(.easeOut(duration: 0.2)) { searching = true } }
        }
        .sensoryFeedback(.selection, trigger: folder)
    }

    /// Later · Inbox · Newsletters · Noise. The black pill slides between them; swipe to move it.
    private var placesRow: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { f in placeButton(f) }
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Places. Swipe left or right to switch.")
    }

    /// Moves to the place on the right (+1) or left (-1). From any other folder, it goes back to Inbox.
    private func step(_ direction: Int) {
        let next: MailFolder
        if let i = tabs.firstIndex(of: folder) {
            let j = i + direction
            guard tabs.indices.contains(j) else { return }
            next = tabs[j]
        } else {
            next = .inbox
        }
        slideDir = direction
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { folder = next; category = nil }
    }

    private func placeButton(_ f: MailFolder) -> some View {
        let selected = folder == f
        // Newsletters show no count: a quiet place to read, not a to-do list.
        let n = f == .later ? model.count(.later, unreadOnly: false) : f == .newsletters ? 0 : model.count(f)
        return Button {
            if let a = tabs.firstIndex(of: folder), let b = tabs.firstIndex(of: f) { slideDir = b >= a ? 1 : -1 }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { folder = f; category = nil }
        } label: {
            HStack(spacing: 6) {
                Text(f.title)
                    .font(.system(size: 15, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if n > 0 {
                    if f == .inbox {
                        Text("\(min(n, 99))")
                            .contentTransition(.numericText())
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 18)
                            .background(Color.white.opacity(selected ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .background { if !selected { AccentFill(radius: 8) } }
                    } else {
                        Text("\(min(n, 99))").font(.system(size: 13, weight: .medium))
                            .contentTransition(.numericText())
                    }
                }
            }
            .animation(.snappy, value: n)
            .foregroundStyle(selected ? Palette.cream : Palette.ink2)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background {
                if selected {
                    AccentFill(radius: 8).matchedGeometryEffect(id: "placePill", in: placesNS)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(n > 0 ? "\(f.title), \(n)" : f.title)
    }

    private func reply(_ message: MailMessage, _ quick: String?) {
        Task {
            let body = await model.body(for: message)
            draft = ComposeDraft.reply(to: message, quick: quick, quoted: body.plainText)
        }
    }
}

/// The less-used places, one tap from the bottom bar.
struct MoreSheet: View {
    @Environment(MailboxModel.self) private var model
    let current: MailFolder
    let onPick: (MailFolder) -> Void
    let onDrafts: () -> Void
    let onSettings: () -> Void
    @State private var showPlans = false

    /// Header + plan card + six rows + divider, with room for the grabber and the home bar.
    static let fittedHeight: CGFloat = 560

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.shownAccount?.email ?? (model.accounts.count > 1 ? "All accounts" : (model.accounts.first?.email ?? "Mailbox")))
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            Button { showPlans = true } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(model.isPremium ? "Premium" : "Free plan").font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text(model.isPremium ? "Your plan" : "\(min(model.summariesThisMonth, model.freeSummaryLimit)) of \(model.freeSummaryLimit) summaries · Upgrade")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.ink2)
                    }
                    if !model.isPremium {
                        UsageBar(fraction: Double(model.summariesThisMonth) / Double(model.freeSummaryLimit))
                    }
                }
                .foregroundStyle(Palette.ink)
                .padding(14)
                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .padding(.bottom, 8)
            .staggered(0)
            row("Archive", symbol: MailFolder.archive.symbolOutline, count: 0, selected: current == .archive) { onPick(.archive) }
                .staggered(1)
            row("Sent", symbol: MailFolder.sent.symbolOutline, count: 0, selected: current == .sent) { onPick(.sent) }
                .staggered(2)
            row("Drafts", symbol: "pencil.line", count: model.drafts.count, selected: false, action: onDrafts)
                .staggered(3)
            row("Spam", symbol: MailFolder.spam.symbolOutline, count: model.count(.spam), selected: current == .spam) { onPick(.spam) }
                .staggered(4)
            row("Trash", symbol: MailFolder.trash.symbolOutline, count: 0, selected: current == .trash) { onPick(.trash) }
                .staggered(5)
            Divider().overlay(Palette.hairline).padding(.vertical, 6)
            row("Settings", symbol: "gearshape", count: 0, selected: false, action: onSettings)
                .staggered(6)
        }
        .padding(.horizontal, 12)
        .padding(.top, 28)
        .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppBackground())
        .sheet(isPresented: $showPlans) { PlansSheet().dismissOnOutsideClick() }
    }

    private func row(_ title: String, symbol: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                AppSymbol(symbol: symbol, size: 18).frame(width: 24)
                Text(title).font(.system(size: 17, weight: selected ? .semibold : .regular))
                Spacer()
                if count > 0 { Text("\(count)").font(.system(size: 15)).foregroundStyle(Palette.ink2) }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(selected ? Palette.sunk : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Big, easy-to-hit segmented control in the spirit of the classic Mailbox header.
struct FolderSwitcher: View {
    @Environment(MailboxModel.self) private var model
    let folders: [MailFolder]
    @Binding var selection: MailFolder
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(folders, id: \.self) { f in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = f }
                } label: {
                    HStack(spacing: 6) {
                        AppSymbol(symbol: f.symbol, size: 14, weight: .bold)
                            .foregroundStyle(selection == f ? Palette.cream : (f == .later ? Palette.snoozeInk : Palette.color(for: f)))
                        Text(f.title).font(.system(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        let n = badge(f)
                        if n > 0 && selection != f {
                            Text("\(n)").font(.system(.caption2, design: .rounded, weight: .bold))
                                .foregroundStyle(Palette.ink2)
                        }
                    }
                    .foregroundStyle(selection == f ? Palette.cream : Palette.ink2)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background {
                        if selection == f {
                            AccentFill(radius: 8).matchedGeometryEffect(id: "pill", in: ns)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == f ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.track, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func badge(_ f: MailFolder) -> Int {
        switch f {
        case .later: return model.count(.later, unreadOnly: false)
        case .noise: return model.count(.noise)
        default: return 0
        }
    }
}



/// The account menu: grows down out of the header in the same colour, with the screen behind dimmed.
/// Tap an account to show only its mail, or All accounts; tap outside (or the title again) to close.
struct AccountFlyout: View {
    @Environment(MailboxModel.self) private var model
    /// The header's height: the menu's rows start below it.
    let top: CGFloat
    let close: () -> Void
    let addAccount: (MailAccount?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: top + 10)
                if model.accounts.count > 1 {
                    Text("Show mail from")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.ink2)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                    row(selected: model.accountFilter == nil, action: { pick(nil) }) {
                        Image(systemName: "tray.2")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 30, height: 30)
                            .background(Color.white, in: Circle())
                    } title: { Text("All accounts") }
                }
                ForEach(model.accounts) { a in
                    row(selected: model.accounts.count == 1 || model.accountFilter == a.id, action: { pick(a.id) }) {
                        AccountAvatar(account: a, size: 30, fallbackInitial: String(a.email.prefix(1)).uppercased())
                    } title: { Text(a.email) }
                }
                Rectangle().fill(Palette.ink.opacity(0.1)).frame(height: 1)
                    .padding(.horizontal, 8).padding(.vertical, 8)
                ForEach(model.accountsElsewhere) { a in
                    plainRow(symbol: "arrow.triangle.2.circlepath", title: "Add \(a.email) from your other device") { addAccount(a) }
                }
                plainRow(symbol: "plus", title: model.canAddAccount ? "Add an account" : "Add an account · Premium") { addAccount(nil) }
            }
            .padding(.horizontal, Metrics.gutter - 8)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                AppBackground()
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22, style: .continuous))
                    .shadow(color: Color(hex: 0x111617).opacity(0.12), radius: 15, y: 10)
                    .ignoresSafeArea(edges: .top)
            }
            // The rest of the screen, dimmed like behind any sheet in the app. A tap closes the menu.
            Color.black.opacity(0.22)
                .frame(height: 1600)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityLabel("Close the account menu")
                .accessibilityAddTraits(.isButton)
        }
    }

    private func pick(_ id: String?) {
        model.accountFilter = id
        close()
    }

    private func row<Icon: View, Title: View>(selected: Bool, action: @escaping () -> Void,
                                             @ViewBuilder icon: () -> Icon, @ViewBuilder title: () -> Title) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon()
                title()
                    .font(.system(size: 16, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.blue)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 52)
            .background(selected ? Color.white.opacity(0.75) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func plainRow(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 30, height: 30)
                Text(title).font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.blue)
            .padding(.horizontal, 8)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
