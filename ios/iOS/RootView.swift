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

    private let folders: [MailFolder] = [.later, .inbox, .noise, .archive]

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                FolderSwitcher(folders: folders, selection: $folder)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                SearchField(text: $search)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                VStack(spacing: 0) {
                    if let problem = model.syncProblem {
                        ProblemBanner(text: problem) { model.syncProblem = nil }
                            .padding(.top, 12)
                    }
                    if folder == .inbox && search.isEmpty {
                        CategoryBar(category: $category).padding(.top, 10).padding(.bottom, 4)
                        ScreenerStrip(onOpen: { path.append($0.id) })
                    }
                    if folder == .spam {
                        Button { withAnimation { folder = .noise } } label: {
                            Label("Back to Noise", systemImage: "chevron.left")
                                .font(.system(.subheadline, weight: .semibold))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Metrics.gutter)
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
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                MessageDetail(messageID: id, onSnooze: { snoozing = $0 }, onReply: reply)
            }
            .overlay(alignment: .bottom) {
                if let toast = model.toast {
                    UndoToast(action: toast) { model.undo() }.padding(.bottom, 8)
                }
            }
            .sensoryFeedback(.success, trigger: model.toast?.id)
        }
        .sheet(item: $snoozing) { SnoozePicker(message: $0) }
        .sheet(item: $draft) { ComposeView(draft: $0) }
        .sheet(isPresented: $showSettings) { NavigationStack { SettingsView().toolbar { doneButton } } }
        .sheet(isPresented: $model.showNotificationPrimer) { NotificationPrimer() }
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
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Eyebrow(text: Formatters.todayEyebrow(model.summary))
                    if model.isSyncing { ProgressView().controlSize(.mini) }
                }
                DisplayTitle(text: folder.title)
            }
            Spacer()
            if !model.drafts.isEmpty {
                Button { showDrafts = true } label: {
                    Text("Drafts \(model.drafts.count)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(height: Metrics.tap)
                        .background(Palette.raised, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.hairlineStrong))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(model.drafts.count) saved drafts")
            }
            CircleIconButton(symbol: "gearshape.fill", label: "Settings") { showSettings = true }
            CircleIconButton(symbol: "square.and.pencil", label: "New email", tint: Palette.ink, filled: true) {
                draft = ComposeDraft()
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func reply(_ message: MailMessage, _ quick: String?) {
        Task {
            let body = await model.body(for: message)
            draft = ComposeDraft.reply(to: message, quick: quick, quoted: body.plainText)
        }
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

