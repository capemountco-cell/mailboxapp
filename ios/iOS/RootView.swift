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

    private let folders: [MailFolder] = [.later, .inbox, .noise, .archive]

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                FolderSwitcher(folders: folders, selection: $folder)
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.bottom, 10)
                SearchField(text: $search)
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.bottom, 10)
                if folder == .inbox && search.isEmpty {
                    CategoryBar(category: $category).padding(.bottom, 6)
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
                if let problem = model.syncProblem {
                    ProblemBanner(text: problem) { model.syncProblem = nil }
                }
                if folder == .noise {
                    NoiseView(search: search, onOpen: { path.append($0.id) },
                              onShowSpam: { withAnimation { folder = .spam } })
                } else {
                    MailList(messages: model.messages(in: folder, category: folder == .inbox ? category : nil, search: search),
                             folder: folder, selection: .constant(nil), onSnooze: { snoozing = $0 })
                }
            }
            .background(Palette.cream.ignoresSafeArea())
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
            CircleIconButton(symbol: "gearshape.fill", label: "Settings") { showSettings = true }
            CircleIconButton(symbol: "square.and.pencil", label: "New email", tint: Palette.blue, filled: true) {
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
                        Text(f.title).font(.system(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        let n = badge(f)
                        if n > 0 && selection != f {
                            Text("\(n)").font(.system(.caption2, design: .rounded, weight: .bold))
                                .foregroundStyle(Palette.color(for: f))
                        }
                    }
                    .foregroundStyle(selection == f ? .white : Palette.ink2)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background {
                        if selection == f {
                            Capsule().fill(Palette.color(for: f)).matchedGeometryEffect(id: "pill", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == f ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.paper, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline))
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

struct ProblemBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.exclamationmark").foregroundStyle(Palette.snooze)
            Text(text).font(.system(.footnote, weight: .medium)).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.ink2)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 14)
        .background(Palette.snooze.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, Metrics.gutter)
        .padding(.bottom, 8)
    }
}
