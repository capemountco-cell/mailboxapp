import SwiftUI
import MailboxCore

/// The swipeable message list shared by iPhone, iPad and Mac.
struct MailList: View {
    @Environment(MailboxModel.self) private var model
    let messages: [MailMessage]
    let folder: MailFolder
    @Binding var selection: String?
    var onSnooze: (MailMessage) -> Void

    var body: some View {
        list
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .refreshable { await model.refresh() }
            .overlay {
                if messages.isEmpty { EmptyState(folder: folder).allowsHitTesting(false) }
            }
    }

    @ViewBuilder private var list: some View {
        List { rows }
    }

    @ViewBuilder private var rows: some View {
            ForEach(messages) { message in
                row(message)
                    .tag(message.id)
                    #if os(macOS)
                    .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                    .listRowBackground(Palette.paper)
                    .listRowSeparator(.hidden)
                    #else
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 16))
                    .listRowBackground(selection == message.id ? Palette.sunk : Palette.paper)
                    .listRowSeparatorTint(Palette.hairline)
                    #endif
                    .swipeActions(edge: .leading, allowsFullSwipe: true) { leadingActions(message) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { trailingActions(message) }
                    .contextMenu { menu(message) }
            }
    }

    @ViewBuilder private func row(_ message: MailMessage) -> some View {
        #if os(iOS)
        NavigationLink(value: message.id) { MessageRow(message: message) }
        #else
        MacMessageRow(message: message, selected: selection == message.id)
            .onTapGesture { selection = message.id }
        #endif
    }

    @ViewBuilder private func leadingActions(_ m: MailMessage) -> some View {
        switch folder {
        case .spam:
            Button { model.perform(.notSpam, on: m) } label: { Label("Not Spam", systemImage: "tray.fill") }
                .tint(Palette.blue)
        case .later:
            Button { model.perform(.unsnooze, on: m) } label: { Label("Inbox", systemImage: "tray.fill") }
                .tint(Palette.blue)
        case .archive, .noise:
            Button { model.perform(.toInbox, on: m) } label: { Label("Inbox", systemImage: "tray.fill") }
                .tint(Palette.blue)
        default:
            Button { model.perform(.archive, on: m) } label: { Label("Archive", systemImage: "checkmark") }
                .tint(Palette.archive)
            Button(role: .destructive) { model.perform(.trash, on: m) } label: { Label("Trash", systemImage: "trash.fill") }
                .tint(Palette.trash)
        }
    }

    @ViewBuilder private func trailingActions(_ m: MailMessage) -> some View {
        if folder == .inbox || folder == .later {
            Button { onSnooze(m) } label: { Label("Later", systemImage: "clock.fill") }
                .tint(Palette.snooze)
            Button { model.perform(.toNoise, on: m) } label: { Label("Noise", systemImage: "tray.2.fill") }
                .tint(Palette.list)
        } else if folder != .spam {
            Button { onSnooze(m) } label: { Label("Later", systemImage: "clock.fill") }
                .tint(Palette.snooze)
            Button { model.perform(.spam, on: m) } label: { Label("Spam", systemImage: "xmark.shield.fill") }
                .tint(Palette.list)
        } else {
            Button(role: .destructive) { model.perform(.trash, on: m) } label: { Label("Trash", systemImage: "trash.fill") }
                .tint(Palette.trash)
        }
    }

    @ViewBuilder private func menu(_ m: MailMessage) -> some View {
        Button { model.perform(.archive, on: m) } label: { Label("Archive", systemImage: "checkmark.circle") }
        Button { onSnooze(m) } label: { Label("Snooze…", systemImage: "clock") }
        Button { model.markRead(m, !m.isRead) } label: {
            Label(m.isRead ? "Mark as Unread" : "Mark as Read", systemImage: m.isRead ? "envelope.badge" : "envelope.open")
        }
        Button { model.toggleFlag(m) } label: { Label(m.isFlagged ? "Unstar" : "Star", systemImage: "star") }
        Divider()
        Menu {
            Button { model.setRule(.inbox, for: m.from.address) } label: { Label("Always put in Inbox", systemImage: "tray") }
            Button { model.setRule(.noise, for: m.from.address) } label: { Label("Always send to Noise", systemImage: "tray.2") }
            Button(role: .destructive) { model.setRule(.block, for: m.from.address) } label: { Label("Block sender", systemImage: "hand.raised") }
        } label: { Label("Everything from \(m.from.displayName)…", systemImage: "person.crop.circle") }
        if m.folder == .spam {
            Button { model.perform(.notSpam, on: m) } label: { Label("Not Spam", systemImage: "tray") }
        } else {
            Button { model.perform(.spam, on: m) } label: { Label("Spam — block sender", systemImage: "xmark.shield") }
        }
        Button(role: .destructive) { model.perform(.trash, on: m) } label: { Label("Move to Trash", systemImage: "trash") }
    }
}

/// Category chips above the inbox.
struct CategoryBar: View {
    @Environment(MailboxModel.self) private var model
    @Binding var category: MailCategory?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "All", count: model.count(.inbox), selected: category == nil) { category = nil }
                ForEach([MailCategory.important, .alert, .everyday], id: \.self) { c in
                    Chip(title: c.shortTitle, count: model.count(.inbox, category: c), color: Palette.color(for: c),
                         selected: category == c) { category = (category == c ? nil : c) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        // Fade at the edge so it's clear the row scrolls.
        .overlay(alignment: .trailing) {
            LinearGradient(colors: [Palette.paper.opacity(0), Palette.paper], startPoint: .leading, endPoint: .trailing)
                .frame(width: 24)
                .allowsHitTesting(false)
        }
    }
}
