import SwiftUI
import AppKit
import MailboxCore

/// The informative panel that drops down from the menu bar.
struct MenuBarPanel: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let summary = model.summary
        VStack(alignment: .leading, spacing: 8) {
            // Black summary card: the at-a-glance line.
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow(text: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()), color: Color(hex: 0xCFC5B5))
                        if model.hasAccounts {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(summary.important + summary.alerts)")
                                    .font(.system(size: 44, weight: .bold))
                                    .tracking(-1.2)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                Text(summary.important + summary.alerts == 1 ? "email needs you" : "emails need you")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                            .foregroundStyle(Palette.cream)
                        } else {
                            Text("Welcome to Mailbox")
                                .font(.system(size: 22, weight: .bold))
                                .tracking(-0.5)
                                .foregroundStyle(Palette.cream)
                        }
                    }
                    Spacer()
                    AppMark(size: 32)
                }
                if model.hasAccounts {
                    // One quiet line for everything that doesn't need you.
                    Text(quietLine(summary))
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: 0xCFC5B5))
                }
            }
            .padding(18)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 12) {
            if model.hasAccounts {
                if let wake = summary.nextWake {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.fill").foregroundStyle(Palette.snoozeInk)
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

            if model.hasAccounts {
                Button {
                    open()
                    NotificationCenter.default.post(name: .mailboxShowNoise, object: nil)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.2")
                        Text("Kept out today · \(summary.keptOutToday)").fontWeight(.semibold)
                        Spacer()
                        Text("Review Noise").font(.system(size: 12)).foregroundStyle(Palette.ink2)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(hex: 0x968872)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
            .padding(14)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
        }
        .padding(8)
        .frame(width: 380)
        .background(Palette.chrome)
    }

    private func quietLine(_ s: InboxSummary) -> String {
        var parts: [String] = []
        if s.alerts > 0 { parts.append(s.alerts == 1 ? "1 money alert" : "\(s.alerts) money alerts") }
        parts.append("\(s.keptOutToday) kept out today")
        if s.snoozed > 0 { parts.append("\(s.snoozed) snoozed") }
        return parts.joined(separator: " · ")
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// A number on the black summary card.
struct DarkStat: View {
    let value: Int
    let title: String
    var highlight = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(highlight ? Color(hex: 0x7FD69A) : Palette.cream)
                .contentTransition(.numericText())
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color(hex: 0xCFC5B5)).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cream.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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
        .background(hovering ? Palette.sunk : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
    }
}
