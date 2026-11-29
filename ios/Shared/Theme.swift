import SwiftUI
import MailboxCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Warm cream paper instead of stark white: easier on the eyes for long reading,
// with ink-dark text for strong contrast. Swipe colours nod to the classic Mailbox app.
extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if os(iOS)
        return Color(UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #else
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
        #endif
    }
}

enum Palette {
    // Captain-style structure, always light: a warm sand frame ("chrome") with content on
    // a lighter paper sheet, small shade steps instead of shadows, and black ink as the one
    // "do this" colour. The app always uses this light look (no dark theme).
    static let chrome = Color(hex: 0xEFE7D8)     // window frame / sidebar
    static let track = Color(hex: 0xE6DCCA)      // segmented-control track, selected sidebar row
    static let cream = Color(hex: 0xFBF6EC)
    static let paper = Color(hex: 0xFFFDF8)      // the content sheet
    static let raised = Color(hex: 0xF8F2E7)     // buttons and cards sitting on paper
    static let sunk = Color(hex: 0xF1E9DA)       // selected row on paper
    static let ink = Color(hex: 0x1E1A16)
    static let ink2 = Color(hex: 0x6B6258)
    static let ink3 = Color(hex: 0x7A7064)
    static let hairline = Color(hex: 0xE3D8C4)
    static let hairlineStrong = Color(hex: 0xDDD1BC)

    static let blue = Color(hex: 0x2B7FD1)      // Mailbox blue
    static let archive = Color(hex: 0x2E8A4E)   // swipe right
    static let snooze = Color(hex: 0xE0A21C)    // swipe left
    static let snoozeInk = Color(hex: 0x8A6200)  // snooze colour for text and icons on light
    static let trash = Color(hex: 0xD9472F)     // long swipe right
    static let list = Color(hex: 0xB07A4A)      // long swipe left
    static let hotStart = Color(hex: 0xFF9A3C)
    static let hotMid = Color(hex: 0xFF4D6D)
    static let hotEnd = Color(hex: 0xD6246E)

    static let hot = LinearGradient(colors: [hotStart, hotMid, hotEnd], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let avatarColors: [Color] = [blue, archive, Color(hex: 0xE08A2B), list, Color(hex: 0x8C6BD6), trash, Color(hex: 0x2BA7A0)]

    static func avatar(for key: String) -> Color {
        var hash: UInt64 = 5381
        for b in key.lowercased().utf8 { hash = (hash &* 33) &+ UInt64(b) }
        return avatarColors[Int(hash % UInt64(avatarColors.count))]
    }

    static func color(for category: MailCategory) -> Color {
        switch category {
        case .important: return trash
        case .alert: return Color(hex: 0x1F7A4D)
        case .everyday: return blue
        case .newsletter: return list
        case .receipt: return archive
        case .spam: return ink3
        }
    }

    static func color(for folder: MailFolder) -> Color {
        switch folder {
        case .inbox: return blue
        case .later: return snooze
        case .noise: return list
        case .archive: return archive
        case .spam: return ink2
        case .trash: return trash
        case .sent: return ink2
        }
    }
}

enum Metrics {
    /// Minimum comfortable tap target.
    static let tap: CGFloat = 48
    static let pill: CGFloat = 56
    static let gutter: CGFloat = 20
    static let radius: CGFloat = 22
}

extension MailFolder {
    var symbol: String {
        switch self {
        case .inbox: return "tray.fill"
        case .later: return "clock.fill"
        case .noise: return "tray.2.fill"
        case .archive: return "checkmark.circle.fill"
        case .spam: return "xmark.shield.fill"
        case .trash: return "trash.fill"
        case .sent: return "paperplane.fill"
        }
    }
}

extension MailCategory {
    /// Short label for chips.
    var shortTitle: String {
        switch self {
        case .alert: return "Money"
        default: return title
        }
    }

    var symbol: String {
        switch self {
        case .important: return "star.fill"
        case .alert: return "creditcard.fill"
        case .everyday: return "bubble.left.and.bubble.right.fill"
        case .newsletter: return "newspaper.fill"
        case .receipt: return "bag.fill"
        case .spam: return "xmark.shield.fill"
        }
    }
}

// MARK: - Reusable pieces

/// Small spaced-out capital label ("TUESDAY · 3 IMPORTANT").
struct Eyebrow: View {
    let text: String
    var color: Color = Palette.ink2

    var body: some View {
        Text(text.uppercased())
            .font(.system(.caption, design: .default, weight: .semibold))
            .tracking(2.2)
            .foregroundStyle(color)
    }
}

/// Big, bold, tightly-tracked title.
struct DisplayTitle: View {
    let text: String
    var size: CGFloat = 34

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .tracking(-0.8)
            .foregroundStyle(Palette.ink)
    }
}

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, hot, destructive }
    var kind: Kind = .primary
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, design: .default, weight: .semibold))
            .tracking(-0.2)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: Metrics.pill)
            .padding(.horizontal, 24)
            .foregroundStyle(foreground)
            .background(background)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(kind == .secondary ? Palette.hairlineStrong : .clear, lineWidth: 1))
            .shadow(color: shadow, radius: configuration.isPressed ? 2 : 6, y: configuration.isPressed ? 1 : 3)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
            .contentShape(Capsule())
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Palette.cream
        case .secondary: return Palette.ink
        case .hot, .destructive: return .white
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .primary: Palette.ink
        case .secondary: Palette.raised
        case .hot: Palette.hot
        case .destructive: Palette.trash
        }
    }

    private var shadow: Color {
        switch kind {
        case .secondary: return .clear
        case .hot: return Palette.hotMid.opacity(0.25)
        default: return .black.opacity(0.10)
        }
    }
}

/// Round icon button with a generous tap area.
struct CircleIconButton: View {
    let symbol: String
    let label: String
    var tint: Color = Palette.ink
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(filled ? .white : tint)
                .frame(width: Metrics.tap, height: Metrics.tap)
                .background(filled ? AnyShapeStyle(tint) : AnyShapeStyle(Palette.raised), in: Circle())
                .overlay(Circle().strokeBorder(filled ? .clear : Palette.hairlineStrong, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}

struct Avatar: View {
    let address: EmailAddress
    var size: CGFloat = 44
    /// Mac list: a steady colour per sender with white initials (as in the Mac design).
    var colored = false

    var body: some View {
        Text(address.initials)
            .font(.system(size: size * 0.36, weight: .bold))
            .foregroundStyle(colored ? Color.white : Palette.ink)
            .frame(width: size, height: size)
            .background(colored ? tint : Palette.track, in: Circle())
            .accessibilityHidden(true)
    }

    private var tint: Color {
        let key = address.address.lowercased().unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return Palette.avatarColors[Int(key % UInt32(Palette.avatarColors.count))]
    }
}

struct Chip: View {
    let title: String
    var count: Int? = nil
    var color: Color = Palette.ink
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
                if let count {
                    Text("\(count)")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(selected ? Palette.cream.opacity(0.25) : color.opacity(0.14), in: Capsule())
                        .foregroundStyle(selected ? Palette.cream : color)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .foregroundStyle(selected ? Palette.cream : Palette.ink)
            .background(selected ? Palette.ink : Palette.raised, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? .clear : Palette.hairlineStrong, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Card: one small shade step up from the paper it sits on, with a hairline.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

extension View {
    /// The Captain-style content panel: paper, inset from the sand frame, rounded, hairline edge.
    /// `phone` rounds only the top corners and runs to the bottom of the screen.
    func paperSheet(phone: Bool = false) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: phone ? 22 : 12, bottomLeadingRadius: phone ? 0 : 12,
            bottomTrailingRadius: phone ? 0 : 12, topTrailingRadius: phone ? 22 : 12, style: .continuous)
        return self
            .background(Palette.paper)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
            .padding(.horizontal, 8)
            .padding(.vertical, phone ? 0 : 8)
            .ignoresSafeArea(edges: phone ? .bottom : [])
    }
}

/// The app mark drawn in code (used in onboarding and the menu bar panel).
struct AppMark: View {
    var size: CGFloat = 72

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(Palette.hot)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "envelope.fill")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(.white)
            )
            .shadow(color: Palette.hotMid.opacity(0.35), radius: size * 0.18, y: size * 0.08)
            .accessibilityHidden(true)
    }
}

enum Formatters {
    static func shortDate(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: date, to: now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    static func wake(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today, " + date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInTomorrow(date) { return "Tomorrow, " + date.formatted(date: .omitted, time: .shortened) }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute())
    }

    static func todayEyebrow(_ summary: InboxSummary) -> String {
        // Counts live in the chips; the eyebrow just gives the date (one place per number).
        Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

struct SearchField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.ink3)
            TextField("Describe an email or file…", text: $text)
                .textFieldStyle(.plain)
                .font(.system(.body))
                .foregroundStyle(Palette.ink)
                .focused($focused)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = ""; focused = false } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.ink3)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16)
        .frame(minHeight: 48)
        .background(Palette.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairlineStrong))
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
