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

struct MacRootView: View {
    @Environment(MailboxModel.self) private var model
    @State private var sidebar: SidebarItem? = .folder(.inbox)
    @State private var selection: String?
    @State private var search = ""
    @State private var snoozing: MailMessage?
    @State private var draft: ComposeDraft?

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sidebarRow(.folder(.inbox), symbol: MailFolder.inbox.symbol, color: Palette.blue, count: model.count(.inbox))
                    sidebarRow(.folder(.later), symbol: MailFolder.later.symbol, color: Palette.snooze, count: model.count(.later, unreadOnly: false))
                    sidebarRow(.folder(.noise), symbol: MailFolder.noise.symbol, color: Palette.list, count: model.count(.noise))
                    sidebarRow(.folder(.archive), symbol: MailFolder.archive.symbol, color: Palette.archive, count: 0)
                    sidebarRow(.folder(.spam), symbol: MailFolder.spam.symbol, color: Palette.ink2, count: model.count(.spam))
                    sidebarRow(.drafts, symbol: "doc.text", color: Palette.ink2, count: model.drafts.count)
                    sidebarRow(.folder(.sent), symbol: MailFolder.sent.symbol, color: Palette.ink2, count: 0)
                    Text("Sorted for you")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.ink3)
                        .padding(.horizontal, 12)
                        .padding(.top, 18)
                        .padding(.bottom, 4)
                    ForEach([MailCategory.important, .alert, .everyday], id: \.self) { c in
                        sidebarRow(.category(c), symbol: c.symbol, color: Palette.color(for: c), count: model.count(.inbox, category: c))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }
            .background(Palette.chrome)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        } content: {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: Formatters.todayEyebrow(model.summary))
                    DisplayTitle(text: sidebar?.title ?? "Inbox", size: 30)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 14)
                .padding(.bottom, 10)
                if let problem = model.syncProblem {
                    ProblemBanner(text: problem) { model.syncProblem = nil }
                }
                if sidebar?.folder == .inbox && search.isEmpty {
                    ScreenerStrip(onOpen: { selection = $0.id })
                }
                if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                    SearchResultsView(text: search, onOpen: { selection = $0.id }, onSuggestion: { search = $0 })
                } else if sidebar == .drafts {
                    DraftsListView(onOpen: { draft = $0 })
                } else if sidebar == .folder(.noise) {
                    NoiseView(search: search, onOpen: { selection = $0.id }, onShowSpam: { sidebar = .folder(.spam) })
                } else {
                    MailList(messages: model.messages(in: sidebar?.folder ?? .inbox, category: sidebar?.category, search: search),
                             folder: sidebar?.folder ?? .inbox, selection: $selection, onSnooze: { snoozing = $0 })
                }
            }
            .frame(minWidth: 360, idealWidth: 420)
            .paperSheet()
            .background(Palette.chrome)
            .searchable(text: $search, placement: .toolbar, prompt: "Describe an email or file…")
            .toolbar {
                ToolbarItemGroup {
                    Button { Task { await model.refresh() } } label: {
                        if model.isSyncing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                    }
                    .help("Check for new mail")
                    Button { draft = ComposeDraft() } label: { Image(systemName: "square.and.pencil") }
                        .help("New email (⌘N)")
                }
            }
            .navigationSplitViewColumnWidth(min: 380, ideal: 440, max: 620)
        } detail: {
            if let selection {
                MessageDetail(messageID: selection, onSnooze: { snoozing = $0 }, onReply: reply)
                    .id(selection)
            } else {
                VStack(spacing: 14) {
                    AppMark(size: 72)
                    DisplayTitle(text: "Pick an email to read", size: 22)
                    Text("Swipe on your trackpad to archive or snooze.").foregroundStyle(Palette.ink2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.chrome)
            }
        }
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
        .onChange(of: sidebar) { _, _ in selection = nil }
        .onAppear {
            model.requestNotificationsIfNeeded()
            model.loadDrafts()
            if draft == nil, let recovered = model.draftToRecover() { draft = recovered }
        }
    }

    private func sidebarRow(_ item: SidebarItem, symbol: String, color: Color, count: Int) -> some View {
        let selected = sidebar == item
        return Button { sidebar = item } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.ink2)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(selected ? Palette.track : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func reply(_ message: MailMessage, _ quick: String?) {
        Task {
            let body = await model.body(for: message)
            draft = ComposeDraft.reply(to: message, quick: quick, quoted: body.plainText)
        }
    }
}
