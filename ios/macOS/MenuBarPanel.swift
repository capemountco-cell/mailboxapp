import SwiftUI
import AppKit
import MailboxCore

/// The informative panel that drops down from the menu bar.
struct MenuBarPanel: View {
    @Environment(MailboxModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    /// Follows the theme chosen in the app, like every other screen.
    private var theme: BackgroundTheme { BackgroundTheme.effective(themeRaw, premium: premium) }

    var body: some View {
        let summary = model.summary
        let needYou = summary.important + summary.alerts
        VStack(alignment: .leading, spacing: 12) {
            // Header: the same calm look as the app — mark, name, date.
            HStack(spacing: 8) {
                // The Mailbox wordmark.
                Image("mb-wordmark").renderingMode(.template).resizable().scaledToFit()
                    .frame(height: 13)
                    .foregroundStyle(Palette.ink)
                    .accessibilityLabel("Mailbox")
                Spacer()
                Text(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
            }

            if model.hasAccounts {
                HStack(alignment: .center, spacing: 8) {
                    Text("\(needYou)")
                        .font(.system(size: 30, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(needYou == 1 ? "email needs you" : "emails need you")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(Palette.ink)
                .animation(.snappy, value: needYou)

                if let wake = summary.nextWake {
                    HStack(spacing: 8) {
                        Image(systemName: "clock").foregroundStyle(Palette.snoozeInk)
                        Text("\(summary.snoozed) in Later · next back \(Formatters.wake(wake))")
                            .foregroundStyle(Palette.ink)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                }

                // Packages on their way (from shipping emails), one quiet line like Later's.
                if PackagesSetting.isOn, !model.shipments.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: model.shipments.first?.stage == .delivered ? "checkmark" : "shippingbox")
                            .foregroundStyle(model.shipments.first?.stage == .delivered ? Tone.good.ink : Tone.info.ink)
                        Text(Shipment.foldedLine(model.shipments))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                }

                // The emails that need you, one line each, on a white card.
                if !summary.topImportant.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(summary.topImportant.enumerated()), id: \.element.id) { i, m in
                            PanelRow(message: m, theme: theme) { open(m) } archive: { model.perform(.archive, on: m) }
                        }
                    }
                    .padding(5)
                    // Solid white with a hairline, like the app's email list (no lines between rows).
                    .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline))
                } else {
                    Text("You’re all caught up.").font(.system(size: 13)).foregroundStyle(Palette.ink2)
                }
            } else {
                Text("Add your email to see what needs you, right here in your menu bar.")
                    .font(.system(size: 13)).foregroundStyle(Palette.ink2)
            }

            // The theme's own deep colour, like the Send button — not black.
            Button { open() } label: {
                HStack(spacing: 8) {
                    Text("Open Mailbox")
                    KeyCap("↩", dark: true)
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(Color(hex: theme.focus), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .keyboardShortcut(.defaultAction)

            HStack {
                Button { Task { await model.refresh() } } label: {
                    HStack(spacing: 6) {
                        if model.isSyncing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                        Text(model.lastSync.map { "Checked \($0.formatted(date: .omitted, time: .shortened))" } ?? "Check now")
                    }
                }
                .buttonStyle(.plain)
                .frame(minHeight: 28)
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }
                    .buttonStyle(.plain)
                    .frame(width: 28, height: 28)
                    .help("Settings")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.plain)
                    .frame(width: 28, height: 28)
                    .help("Quit Mailbox")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.ink2)
        }
        .padding(16)
        .frame(width: 360)
        .background(AppBackground())
        .background(MenuBarPinner())
    }

    private func open(_ message: MailMessage? = nil) {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        // Bring the main window forward even if it was already open behind other apps.
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true || $0.title == "Mailbox" }) {
            window.makeKeyAndOrderFront(nil)
        }
        if let message {
            // Give a just-opened window a moment to start listening.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NotificationCenter.default.post(name: .mailboxOpenMessage, object: message.id)
            }
        }
        // The menu bar panel closes by itself once the main window comes forward.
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
        .background(Palette.cream.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct StatTile: View {
    let title: String
    let value: Int
    let symbol: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AppSymbol(symbol: symbol, size: 13, weight: .bold).foregroundStyle(color)
            Text("\(value)")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())
            Text(title).font(.system(.caption, weight: .medium)).foregroundStyle(Palette.ink2).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Palette.hairline))
    }
}

struct PanelRow: View {
    let message: MailMessage
    var theme: BackgroundTheme = .porcelain
    let open: () -> Void
    let archive: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: message.isRead ? "envelope.open" : "envelope.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(message.isRead ? Palette.ink3 : Palette.ink)
                .frame(width: 14)
            Text(message.from.displayName)
                .font(.system(size: 13, weight: message.isRead ? .regular : .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 92, alignment: .leading)
                .lineLimit(1)
            Text(message.gist ?? message.subject)
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: 0x2A3335))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hovering {
                Button(action: archive) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color(hex: theme.focus), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Archive")
            } else {
                Text(Formatters.shortDate(message.date)).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Palette.ink2)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 34)
        // Hover looks like the selected email in the app: a faint theme tint and a thin theme outline.
        .background {
            if hovering {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color(hex: theme.selection).opacity(0.8), lineWidth: 1))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }
}


/// Keeps the panel's top edge right under the menu bar. AppKit keeps a window's bottom corner where it is
/// when the window gets shorter, so when the panel's content shrank while it was open (emails handled, the
/// list emptied to "You're all caught up"), the whole panel slid down the screen and left a gap under the
/// menu bar. This keeps it hanging from the menu bar whatever its height.
private struct MenuBarPinner: NSViewRepresentable {
    final class PinView: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window,
                                                              queue: .main) { [weak self] _ in self?.pin() }
            pin()
        }

        func pin() {
            guard let window, let screen = window.screen ?? NSScreen.main else { return }
            // The panel hangs from the bottom edge of the menu bar.
            let top = screen.visibleFrame.maxY
            // Only close a gap (never push it up: with an auto-hiding menu bar the system places it itself).
            guard window.isVisible, top - window.frame.maxY > 0.5 else { return }
            window.setFrameOrigin(NSPoint(x: window.frame.minX, y: top - window.frame.height))
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }

    func makeNSView(context: Context) -> PinView { PinView() }
    func updateNSView(_ view: PinView, context: Context) { DispatchQueue.main.async { view.pin() } }
}
