import SwiftUI
import MailboxCore
#if canImport(QuickLook)
import QuickLook
#endif

/// One understood piece of a search, shown as a removable chip.
enum SearchChip: Hashable, Identifiable {
    case from(String), to(String), date, file(String), attachment, unread, starred, folder, keyword(String)

    var id: String {
        switch self {
        case .from(let s): return "from:" + s
        case .to(let s): return "to:" + s
        case .file(let s): return "file:" + s
        case .keyword(let s): return "kw:" + s
        default: return String(describing: self)
        }
    }

    static func chips(for q: SearchQuery) -> [(SearchChip, String)] {
        var out: [(SearchChip, String)] = []
        out += q.from.map { (.from($0), "From \($0.capitalized)") }
        out += q.to.map { (.to($0), "To \($0.capitalized)") }
        if let label = SearchQuery.dateLabelForChip(q) { out.append((.date, label)) }
        out += q.fileTypes.map { (.file($0), $0.count <= 4 ? $0.uppercased() : $0.capitalized) }
        if q.hasAttachment == true && q.fileTypes.isEmpty { out.append((.attachment, "Has attachment")) }
        if q.unread == true { out.append((.unread, "Unread")) }
        if q.starred == true { out.append((.starred, "Starred")) }
        if let f = q.folder { out.append((.folder, "In \(f.title)")) }
        out += q.keywords.map { (.keyword($0), "\u{201C}\($0)\u{201D}") }
        return out
    }

    func remove(from q: inout SearchQuery) {
        switch self {
        case .from(let s): q.from.removeAll { $0 == s }
        case .to(let s): q.to.removeAll { $0 == s }
        case .date: q.dateFrom = nil; q.dateTo = nil
        case .file(let s): q.fileTypes.removeAll { $0 == s }; if q.fileTypes.isEmpty { q.hasAttachment = nil }
        case .attachment: q.hasAttachment = nil
        case .unread: q.unread = nil
        case .starred: q.starred = nil
        case .folder: q.folder = nil
        case .keyword(let s): q.keywords.removeAll { $0 == s }
        }
    }
}

extension SearchQuery {
    static func dateLabelForChip(_ q: SearchQuery) -> String? {
        q.chips().first { c in
            !c.hasPrefix("From ") && !c.hasPrefix("To ") && !c.hasPrefix("\u{201C}") && !c.hasPrefix("In ")
                && !["Unread", "Starred", "Has attachment"].contains(c) && !q.fileTypes.contains(where: { c.lowercased() == $0 || c == $0.uppercased() || c == $0.capitalized })
        }
    }
}

/// Describe-it search: instant on-device results, refined by the smart reader, plus older mail from the provider.
struct SearchResultsView: View {
    @Environment(MailboxModel.self) private var model
    let text: String
    var onOpen: (MailMessage) -> Void
    var onSuggestion: (String) -> Void

    @State private var query = SearchQuery()
    @State private var removed: Set<SearchChip> = []
    @State private var refined = false
    @State private var older: [MailMessage] = []
    @State private var searchingOlder = false
    @State private var olderDone = false
    @State private var previewURL: URL?
    @State private var downloading: String?
    @State private var problem: String?

    private var effective: SearchQuery {
        var q = query
        for chip in removed { chip.remove(from: &q) }
        return q
    }

    var body: some View {
        let q = effective
        let results = model.search(q)
        let olderOnly = older.filter { o in !results.messages.contains { $0.id == o.id } }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    suggestions
                } else {
                    chipsRow(q)
                    if results.isLoose {
                        Text("Nothing had all of these, so here are emails that match some of them.")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !results.attachments.isEmpty { filesSection(results.attachments) }
                    emailsSection(results.messages)
                    olderSection(olderOnly)
                }
                privacyNote
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(Palette.paper)
        .task(id: text) { await run() }
        #if canImport(QuickLook)
        .quickLookPreview($previewURL)
        #endif
    }

    private func run() async {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        removed = []
        older = []
        olderDone = false
        refined = false
        guard !trimmed.isEmpty else { query = SearchQuery(); return }
        // Instant, on-device understanding.
        query = QueryParser.parse(trimmed)
        // Wait for a pause in typing before asking for help.
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        if let smart = await model.understand(trimmed), !Task.isCancelled, !smart.isEmpty {
            withAnimation(.easeInOut(duration: 0.2)) { query = smart; refined = true }
        }
        guard !Task.isCancelled else { return }
        // Older mail from the provider when the device copy doesn't have enough.
        if model.search(effective).messages.count < 8 {
            await loadOlder()
        }
    }

    private func loadOlder() async {
        searchingOlder = true
        let found = await model.searchOlder(effective)
        if !Task.isCancelled {
            withAnimation { older = found }
            olderDone = true
        }
        searchingOlder = false
    }

    // MARK: Pieces

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: "Describe what you're looking for")
            ForEach(["the PDF Jordan sent in October", "receipts from last month", "photos from the last 2 weeks",
                     "unread from Mom", "flight to Denver"], id: \.self) { s in
                Button { onSuggestion(s) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.ink2)
                        Text(s).foregroundStyle(Palette.ink)
                        Spacer()
                        Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(Palette.ink2)
                    }
                    .font(.system(size: 16))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !model.recentAttachments.isEmpty {
                filesSection(Array(model.recentAttachments.prefix(6)), title: "Recent files")
                    .padding(.top, 8)
            }
        }
    }

    private func chipsRow(_ q: SearchQuery) -> some View {
        let chips = SearchChip.chips(for: q)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(refined ? "Looking for" : "Reading…").font(.system(size: 12)).foregroundStyle(Palette.ink2)
                if !refined { ProgressView().controlSize(.mini) }
            }
            FlowLayout(spacing: 6) {
                ForEach(chips, id: \.0.id) { chip, label in
                    Button {
                        withAnimation { _ = removed.insert(chip) }
                    } label: {
                        HStack(spacing: 4) {
                            Text(label).lineLimit(1)
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.cream)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(Palette.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(label)")
                }
            }
        }
    }

    private func filesSection(_ files: [(message: MailMessage, attachment: AttachmentInfo)], title: String = "Files") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "\(title) · \(files.count)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(Array(files.prefix(12).enumerated()), id: \.offset) { _, item in
                    FileCard(message: item.message, attachment: item.attachment,
                             busy: downloading == item.message.id + item.attachment.filename) {
                        Task { await open(item.attachment, of: item.message) }
                    }
                }
            }
            if let problem {
                Text(problem).font(.system(size: 13)).foregroundStyle(Palette.trash)
            }
        }
    }

    private func emailsSection(_ messages: [MailMessage]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Eyebrow(text: messages.isEmpty ? "No matching emails on this device" : "Emails · \(messages.count)")
                .padding(.bottom, 4)
            ForEach(messages.prefix(60)) { m in
                Button { onOpen(m) } label: { MessageRow(message: m) }
                    .buttonStyle(.plain)
                Divider().overlay(Palette.hairline)
            }
        }
    }

    @ViewBuilder private func olderSection(_ messages: [MailMessage]) -> some View {
        if searchingOlder {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking older mail with your email provider…").font(.system(size: 13)).foregroundStyle(Palette.ink2)
            }
        } else if !messages.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: "Older mail · \(messages.count)").padding(.bottom, 4)
                ForEach(messages) { m in
                    Button { onOpen(m) } label: { MessageRow(message: m) }
                        .buttonStyle(.plain)
                    Divider().overlay(Palette.hairline)
                }
            }
        } else if !olderDone {
            Button { Task { await loadOlder() } } label: {
                Label("Search older mail too", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: false))
        }
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield").foregroundStyle(Palette.ink2)
            Text("Matched on this device. Older mail is checked with your email provider, never our servers.")
                .font(.system(size: 12)).foregroundStyle(Palette.ink2)
        }
        .padding(.top, 6)
    }

    private func open(_ attachment: AttachmentInfo, of message: MailMessage) async {
        problem = nil
        downloading = message.id + attachment.filename
        defer { downloading = nil }
        do {
            previewURL = try await model.download(attachment, of: message)
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "Couldn't download that file."
        }
    }
}

struct FileCard: View {
    let message: MailMessage
    let attachment: AttachmentInfo
    var busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    FileTypeTile(kind: attachment.kind)
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                }
                Text(attachment.filename)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(message.from.displayName) · \(Formatters.shortDate(message.date)) · \(ByteCountFormatter.string(fromByteCount: Int64(attachment.size), countStyle: .file))")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink2)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairlineStrong))
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(attachment.filename), from \(message.from.displayName)")
        .accessibilityHint("Downloads and previews the file")
    }
}

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}


/// A small document tile with its type written on it (PDF, DOC, XLS…). Colour marks the type;
/// the letters keep it readable without colour.
struct FileTypeTile: View {
    let kind: FileKind
    var width: CGFloat = 34
    var height: CGFloat = 40

    static func colors(_ kind: FileKind) -> (ink: Color, tint: Color) {
        switch kind {
        case .pdf: return (Color(hex: 0xB3261E), Color(hex: 0xFDE8E4))
        case .doc: return (Color(hex: 0x1F4FB8), Color(hex: 0xE3EBFD))
        case .sheet: return (Color(hex: 0x1D6B3A), Color(hex: 0xE3F1E7))
        case .slides: return (Color(hex: 0x9A4500), Color(hex: 0xFDEBDD))
        case .image: return (Color(hex: 0x6B3FA0), Color(hex: 0xEFE7F8))
        case .invite: return (Color(hex: 0x0F6660), Color(hex: 0xE0F2F1))
        case .archive, .audio, .video, .other: return (Color(hex: 0x4A4950), Color(hex: 0xEFECE6))
        }
    }

    static func glyph(_ kind: FileKind) -> String {
        switch kind {
        case .pdf: return "mb-file-pdf"
        case .doc: return "mb-file-doc"
        case .sheet: return "mb-file-xls"
        case .slides: return "mb-file-ppt"
        case .image: return "mb-file-img"
        case .archive: return "mb-file-zip"
        case .invite: return "mb-file-ics"
        case .audio, .video, .other: return "mb-file-generic"
        }
    }

    var body: some View {
        let c = Self.colors(kind)
        Glyph(Self.glyph(kind), size: width * 0.72)
            .foregroundStyle(c.ink)
            .frame(width: width, height: height)
            .background(c.tint, in: RoundedRectangle(cornerRadius: width * 0.18, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel(kind.description)
    }
}

/// Tiny inline type label for list rows (replaces the paperclip when the type is known).
struct FileTypeBadge: View {
    let kind: FileKind

    var body: some View {
        let c = FileTypeTile.colors(kind)
        Glyph(FileTypeTile.glyph(kind), size: 16)
            .foregroundStyle(c.ink)
            .accessibilityElement()
            .accessibilityLabel("Has \(kind.description.lowercased())")
    }
}
