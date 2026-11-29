import SwiftUI
import AppKit
import MailboxCore

/// The informative panel that drops down from the menu bar.
struct MenuBarPanel: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let summary = model.summary
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    Text(model.hasAccounts ? summary.headline : "Welcome to Mailbox")
                        .font(.system(size: 22, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(Palette.ink)
                }
                Spacer()
                AppMark(size: 36)
            }

            if model.hasAccounts {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "Need you", value: summary.important + summary.alerts, symbol: "star.fill", color: Palette.trash)
                    StatTile(title: "Account & money", value: summary.alerts, symbol: "creditcard.fill", color: Palette.color(for: .alert))
                    StatTile(title: "Kept out today", value: summary.keptOutToday, symbol: "tray.2.fill", color: Palette.list)
                    StatTile(title: "Spam blocked today", value: summary.spamCaughtToday, symbol: "xmark.shield.fill", color: Palette.archive)
                }

                if let wake = summary.nextWake {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.fill").foregroundStyle(Palette.snooze)
                        Text("\(summary.snoozed) snoozed · next back \(Formatters.wake(wake))")
                            .font(.system(.footnote, weight: .medium))
                            .foregroundStyle(Palette.ink)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.snooze.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if !summary.topImportant.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(text: "Needs you")
                        ForEach(summary.topImportant) { m in
                            PanelRow(message: m) {
                                open()
                            } archive: {
                                model.perform(.archive, on: m)
                            }
                        }
                    }
                }
            } else {
                Text("Add your email to see what’s important at a glance, right here in your menu bar.")
                    .font(.system(.subheadline)).foregroundStyle(Palette.ink2)
            }

            Button("Open Mailbox") { open() }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)

            HStack {
                Button { Task { await model.refresh() } } label: {
                    HStack(spacing: 6) {
                        if model.isSyncing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                        Text(model.lastSync.map { "Checked \($0.formatted(date: .omitted, time: .shortened))" } ?? "Check now")
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.ink2)
                .frame(minHeight: 32)
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.ink2)
                    .frame(width: 32, height: 32)
                    .help("Settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.ink2)
                    .frame(width: 32, height: 32)
                    .help("Quit Mailbox")
            }
            .font(.system(.footnote, weight: .medium))
        }
        .padding(18)
        .frame(width: 360)
        .background(Palette.cream)
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct StatTile: View {
    let title: String
    let value: Int
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(color)
            Text("\(value)")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())
            Text(title).font(.system(.caption, weight: .medium)).foregroundStyle(Palette.ink2).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline))
    }
}

struct PanelRow: View {
    let message: MailMessage
    let open: () -> Void
    let archive: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Avatar(address: message.from, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(message.from.displayName).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Text(message.gist ?? message.subject).font(.system(.caption)).foregroundStyle(Palette.ink2).lineLimit(1)
            }
            Spacer()
            if hovering {
                Button(action: archive) {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(Palette.archive, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Archive")
            } else {
                Text(Formatters.shortDate(message.date)).font(.system(.caption2)).foregroundStyle(Palette.ink3)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .background(hovering ? Palette.sunk : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
    }
}
