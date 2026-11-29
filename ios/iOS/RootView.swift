import SwiftUI
import MailboxCore

struct RootView: View {
    @Environment(MailboxModel.self) private var model
    @State private var folder: MailFolder = .inbox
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
    @FocusState private var searchFocused: Bool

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
                    if let problem = model.syncProblem {
                        ProblemBanner(text: problem) { model.syncProblem = nil }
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
                    } else if folder == .noise {
                        NoiseView(search: search, onOpen: { path.append($0.id) },
                                  onShowSpam: { withAnimation { folder = .spam } })
                    } else {
                        MailList(messages: model.messages(in: folder, category: folder == .inbox ? category : nil, search: search),
                                 folder: folder, selection: .constant(nil), onSnooze: { snoozing = $0 })
                    }
                }
            }
            .background(Palette.paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { tabBar }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                MessageDetail(messageID: id, onSnooze: { snoozing = $0 }, onReply: reply)
            }
            .overlay(alignment: .bottom) {
                if let toast = model.toast {
                    UndoToast(action: toast) { model.undo() }.padding(.bottom, 76)
                }
            }
            .sensoryFeedback(.success, trigger: model.toast?.id)
        }
        .sheet(item: $snoozing) { SnoozePicker(message: $0) }
        .sheet(item: $draft) { ComposeView(draft: $0) }
        .sheet(isPresented: $showSettings) { NavigationStack { SettingsView().toolbar { doneButton } } }
        .sheet(isPresented: $model.showNotificationPrimer) { NotificationPrimer() }
        .sheet(isPresented: $showPlans) { PlansSheet() }
        .sheet(isPresented: $showMore) {
            MoreSheet(current: folder, onPick: { f in
                showMore = false
                withAnimation { folder = f }
            }, onDrafts: {
                showMore = false
                Task { try? await Task.sleep(nanoseconds: 400_000_000); showDrafts = true }
            }, onSettings: {
                showMore = false
                Task { try? await Task.sleep(nanoseconds: 400_000_000); showSettings = true }
            })
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showDrafts) {
            NavigationStack {
                DraftsListView(onOpen: { d in
                    showDrafts = false
                    Task { try? await Task.sleep(nanoseconds: 400_000_000); draft = d }
                })
                .navigationTitle("Drafts")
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

    /// Full-width page header: compose top right, then the date and a large title.
    /// While searching, the search field takes the title's place.
    @ViewBuilder private var header: some View {
        if searching {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.ink2)
                    TextField("Describe an email or file…", text: $search)
                        .font(.system(size: 16))
                        .foregroundStyle(Palette.ink)
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.ink3)
                                .frame(width: 32, height: 40)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(Palette.sunk, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Button("Cancel") { endSearch() }
                    .font(.system(size: 16))
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 8)
            .padding(.bottom, 10)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    if model.isSyncing { ProgressView().controlSize(.small) }
                    Spacer()
                    Button { draft = ComposeDraft() } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New email")
                }
                .frame(height: 44)
                Text(subtitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.ink2)
                Text(folder.title)
                    .font(.system(size: 34, weight: .bold))
                    .tracking(-0.8)
                    .foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 6)
        }
    }

    private var subtitle: String {
        let day = Date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        let unread = model.count(folder)
        return unread > 0 && folder != .later ? "\(day) · \(unread) unread" : day
    }

    private func startSearch() {
        withAnimation(.easeOut(duration: 0.2)) { searching = true }
        searchFocused = true
    }

    private func endSearch() {
        search = ""
        searchFocused = false
        withAnimation(.easeOut(duration: 0.2)) { searching = false }
    }

    /// A real tab bar, flush with the bottom edge (where thumbs rest), with a hairline on top.
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { f in tabButton(f) }
            barItem("Search", symbol: "magnifyingglass", selected: searching) {
                searching ? endSearch() : startSearch()
            }
            barItem(moreTitle, symbol: "ellipsis", selected: !tabs.contains(folder) && !searching,
                    dot: !model.drafts.isEmpty) { showMore = true }
                .accessibilityLabel(model.drafts.isEmpty ? "More places" : "More places, \(model.drafts.count) drafts")
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background(Palette.paper.opacity(0.97).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .sensoryFeedback(.selection, trigger: folder)
    }

    private var moreTitle: String { tabs.contains(folder) ? "More" : folder.title }

    private func barItem(_ title: String, symbol: String, selected: Bool, dot: Bool = false,
                         badge: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: selected ? .semibold : .regular))
                    .frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 99 ? "99+" : "\(badge)")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 17, minHeight: 17)
                                .background(Palette.blue, in: Capsule())
                                .offset(x: 12, y: -4)
                        } else if dot {
                            Circle().fill(Palette.blue).frame(width: 7, height: 7).offset(x: 5, y: -1)
                        }
                    }
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Palette.ink : Palette.ink3)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func tabButton(_ f: MailFolder) -> some View {
        let selected = folder == f && !searching
        let n = f == .later ? model.count(.later, unreadOnly: false) : model.count(f)
        return barItem(f.title, symbol: selected ? f.symbolFilled : f.symbolOutline, selected: selected,
                       badge: f == .inbox ? n : 0) {
            if searching { endSearch() }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { folder = f; category = nil }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("More")
                .font(.system(size: 20, weight: .bold))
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
                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)
            row("Archive", symbol: MailFolder.archive.symbolOutline, count: 0, selected: current == .archive) { onPick(.archive) }
            row("Sent", symbol: MailFolder.sent.symbolOutline, count: 0, selected: current == .sent) { onPick(.sent) }
            row("Drafts", symbol: "pencil.line", count: model.drafts.count, selected: false, action: onDrafts)
            row("Spam", symbol: MailFolder.spam.symbolOutline, count: model.count(.spam), selected: current == .spam) { onPick(.spam) }
            row("Trash", symbol: MailFolder.trash.symbolOutline, count: 0, selected: current == .trash) { onPick(.trash) }
            Divider().overlay(Palette.hairline).padding(.vertical, 6)
            row("Settings", symbol: "gearshape", count: 0, selected: false, action: onSettings)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 36)
        .background(Palette.paper)
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showPlans) { PlansSheet() }
    }

    private func row(_ title: String, symbol: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 24)
                Text(title).font(.system(size: 17, weight: selected ? .semibold : .regular))
                Spacer()
                if count > 0 { Text("\(count)").font(.system(size: 15)).foregroundStyle(Palette.ink2) }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(selected ? Palette.sunk : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                        Image(systemName: f.symbol).font(.system(size: 14, weight: .bold))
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
                            Capsule().fill(Palette.ink).matchedGeometryEffect(id: "pill", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == f ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.track, in: Capsule())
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

