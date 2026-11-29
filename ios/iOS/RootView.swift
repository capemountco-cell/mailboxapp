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
    @FocusState private var searchFocused: Bool

    /// Redesign: places live in a bottom bar, in thumb reach (Fitts's law). The top only informs.
    private let tabs: [MailFolder] = [.later, .inbox, .noise]

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                VStack(spacing: 0) {
                    if let problem = model.syncProblem {
                        ProblemBanner(text: problem) { model.syncProblem = nil }
                            .padding(.top, 12)
                    }
                    UsageBanner(onUpgrade: { showPlans = true })
                        .padding(.horizontal, 12)
                        .padding(.top, 12)
                    if folder == .inbox && search.isEmpty {
                        CategoryBar(category: $category).padding(.top, 10).padding(.bottom, 4)
                        ScreenerStrip(onOpen: { path.append($0.id) })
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
                .paperSheet(phone: true)
            }
            .background(Palette.chrome.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomControls }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                MessageDetail(messageID: id, onSnooze: { snoozing = $0 }, onReply: reply)
            }
            .overlay(alignment: .bottom) {
                if let toast = model.toast {
                    UndoToast(action: toast) { model.undo() }.padding(.bottom, 150)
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

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink2)
                    if model.isSyncing { ProgressView().controlSize(.mini) }
                }
                Text(folder.title)
                    .font(.system(size: 32, weight: .bold))
                    .tracking(-0.8)
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var subtitle: String {
        let day = Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        let unread = model.count(folder)
        return unread > 0 && folder != .later ? "\(day) · \(unread) unread" : day
    }

    /// Everything you tap sits here, in the thumb's easy reach.
    private var bottomControls: some View {
        VStack(spacing: 10) {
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
                        Button { search = ""; searchFocused = false } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.ink3)
                                .frame(width: 32, height: 44)
                        }
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(Palette.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline))

                Button { draft = ComposeDraft() } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Palette.cream)
                        .frame(width: 52, height: 52)
                        .background(Palette.ink, in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New email")
            }
            if !searchFocused {
                HStack(spacing: 4) {
                    ForEach(tabs, id: \.self) { f in tabButton(f) }
                    Button { showMore = true } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold))
                                .frame(height: 22)
                            Text(moreTitle).font(.system(size: 11, weight: tabs.contains(folder) ? .medium : .bold))
                        }
                        .foregroundStyle(tabs.contains(folder) ? Color(hex: 0x4A4950) : Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(tabs.contains(folder) ? .clear : Palette.sunk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if !model.drafts.isEmpty {
                                Circle().fill(Color(hex: 0xE8742A)).frame(width: 7, height: 7).padding(10)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.drafts.isEmpty ? "More places" : "More places, \(model.drafts.count) drafts")
                }
                .padding(6)
                .background(Palette.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.hairline))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Palette.chrome.opacity(0.96).ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: searchFocused)
        .sensoryFeedback(.selection, trigger: folder)
    }

    private var moreTitle: String { tabs.contains(folder) ? "More" : folder.title }

    private func tabButton(_ f: MailFolder) -> some View {
        let selected = folder == f
        let n = f == .later ? model.count(.later, unreadOnly: false) : model.count(f)
        return Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { folder = f; category = nil } } label: {
            VStack(spacing: 3) {
                Image(systemName: selected ? f.symbolFilled : f.symbolOutline)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(n > 0 && f != .inbox ? "\(f.title) \(n)" : f.title)
                    .font(.system(size: 11, weight: selected ? .bold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Palette.ink : Color(hex: 0x4A4950))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(selected ? Palette.sunk : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if f == .inbox && n > 0 {
                    Text("\(n)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Palette.blue, in: Capsule())
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                        Text("Free plan").font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text("\(min(model.summariesThisMonth, model.freeSummaryLimit)) of \(model.freeSummaryLimit) summaries · Upgrade")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.ink2)
                    }
                    UsageBar(fraction: Double(model.summariesThisMonth) / Double(model.freeSummaryLimit))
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
        .padding(.top, 24)
        .background(Palette.paper)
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

