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

/// How a notification feels. The whole block takes the colour, so good or bad reads at a
/// glance without hunting for the icon; the icon and words use a darker shade of the same hue.
/// The meaning never changes with the theme (green is always good), but on a theme of the same
/// hue (green on Sage, amber on Amber, red on Crimson, blue-grey on Sky and Slate) the block
/// uses a deeper shade so it still stands out from the background.
enum Tone {
    case good, bad, warn, info

    /// The background theme whose colour is close to this tone's.
    private func blends(with theme: BackgroundTheme) -> Bool {
        switch self {
        case .good: return theme == .sage
        case .bad: return theme == .crimson
        case .warn: return theme == .amber
        case .info: return theme == .sky || theme == .slate
        }
    }

    func fill(on theme: BackgroundTheme = .porcelain) -> Color {
        let deep = blends(with: theme)
        switch self {
        case .good: return Color(hex: deep ? 0xD0E6D4 : 0xE1EFE3)
        case .bad: return Color(hex: deep ? 0xF3D0CA : 0xF9E4E1)
        case .warn: return Color(hex: deep ? 0xF5E0B3 : 0xFBF0DA)
        case .info: return Color(hex: deep ? 0xD4E2E6 : 0xE5EDEF)
        }
    }
    func edge(on theme: BackgroundTheme = .porcelain) -> Color {
        let deep = blends(with: theme)
        switch self {
        case .good: return Color(hex: deep ? 0xA3CAAB : 0xC7DECC)
        case .bad: return Color(hex: deep ? 0xE2A69C : 0xF0C9C3)
        case .warn: return Color(hex: deep ? 0xDDBF7F : 0xEFDDB7)
        case .info: return Color(hex: deep ? 0xA9C3CA : 0xCCDCE0)
        }
    }
    var ink: Color {
        switch self {
        case .good: return Color(hex: 0x2E5A34)
        case .bad: return Color(hex: 0x8C2A1F)
        case .warn: return Color(hex: 0x744B08)
        case .info: return Color(hex: 0x2C4A52)
        }
    }
}

/// The block every notification sits in: its tone's fill and a fine edge of the same hue,
/// deepened on a theme of the same colour.
private struct ToneBlock: ViewModifier {
    let tone: Tone
    let radius: CGFloat
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false

    func body(content: Content) -> some View {
        // Meaning is carried by the words and icon in the tone's colour; the block itself stays white.
        content
            .background(Color.white, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.hairline))
    }
}

extension View {
    func toneBlock(_ tone: Tone, radius: CGFloat = 8) -> some View {
        modifier(ToneBlock(tone: tone, radius: radius))
    }
}

enum Palette {
    // Captain-style structure, always light: a warm sand frame ("chrome") with content on
    // a lighter paper sheet, small shade steps instead of shadows, and black ink as the one
    // "do this" colour. The app always uses this light look (no dark theme).
    // Redesign: neutral, calm surfaces; colour only where it means something.
    // Black ink = the action. Blue = unread. Soft tints = meaning (money, important, later).
    // Colour rules (2026-12): a white page and cool, slightly blue greys; one colour (the teal) for the one
    // thing to do, what's selected and progress; meaning colours (money in, due, trouble) as words and small
    // icons, not boxes; secondary buttons and tabs as soft grey pills without outlines.
    static let chrome = Color(hex: 0xF8F9FB)     // side panels and the frame behind sheets
    static let track = Color(hex: 0xF0F1F4)      // soft grey fill: selected tab, segmented track
    static let cream = Color(hex: 0xFFFFFF)      // text on dark
    static let paper = Color(hex: 0xFFFFFF)      // the page
    static let raised = Color(hex: 0xF4F5F8)     // fields and chips on the page
    static let sunk = Color(hex: 0xF0F1F4)       // soft pills, open/selected row
    static let ink = Color(hex: 0x1E1E2A)
    static let ink2 = Color(hex: 0x535461)
    static let ink3 = Color(hex: 0x70707D)
    static let hairline = Color(hex: 0xE2E3E9)
    static let hairlineStrong = Color(hex: 0xC9CAD3) // edges of things you type in or tap

    static let blue = Color(hex: 0x2E6B6A)       // the one accent: unread, links (deep teal)
    static let archive = Color(hex: 0x1F8A4C)    // money & security, archive, verified
    static let snooze = Color(hex: 0xE0A21C)     // swipe left
    static let snoozeInk = Color(hex: 0x8A6200)  // Later text and icons
    static let snoozeTint = Color(hex: 0xFDF0DD)
    static let trash = Color(hex: 0xD2483A)
    static let importantInk = Color(hex: 0xA8331F)
    static let importantTint = Color(hex: 0xF9E5E2)
    static let moneyInk = Color(hex: 0x1F6B3B)
    static let moneyTint = Color(hex: 0xE1F2E7)
    static let list = Color(hex: 0x8A5A2B)       // Noise / files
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
        case .newsletter: return blue
        case .promotion: return list
        case .receipt: return archive
        case .spam: return ink3
        }
    }

    static func color(for folder: MailFolder) -> Color {
        switch folder {
        case .inbox: return blue
        case .later: return snooze
        case .newsletters: return blue
        case .noise: return list
        case .archive: return archive
        case .spam: return ink2
        case .trash: return trash
        case .sent: return ink2
        }
    }
}

/// Soft teal light coming in from the top right, at an angle, over a pale grey-white base.
/// Background themes. Porcelain is free; the rest come with Premium.
enum BackgroundTheme: String, CaseIterable, Identifiable {
    case porcelain, sage, sky, slate, amber, crimson

    static let storageKey = "mailboxTheme"
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var isPremium: Bool { self != .porcelain }

    /// The theme's two gradient stops (first → second).
    var stops: (UInt32, UInt32) {
        switch self {
        case .porcelain: return (0xF5F6F7, 0xDCE0E3)
        case .sage:      return (0xEDF3EC, 0xD5E3D5)
        case .sky:       return (0xEFF6F8, 0xD3E8E8)
        case .slate:     return (0xF1F3F5, 0xDCE1E5)
        case .amber:     return (0xFBF4E9, 0xF1DDBD)
        case .crimson:   return (0xFBF0EF, 0xEBC7C3)
        }
    }

    /// The light from the top corner: a deeper shade of the theme's colour, as strong as the original teal
    /// (covers part of the screen only).
    var glow: UInt32 {
        switch self {
        case .porcelain: return 0xA7AFB5 // cool silver
        case .sage:      return 0x86B386
        case .sky:       return 0x6FB3BA
        case .slate:     return 0x8C9DB0
        case .amber:     return 0xE0A85C
        case .crimson:   return 0xD58A82
        }
    }

    /// How strong the corner light is. Amber and Crimson are the loudest colours, so they get a little less.
    var glowStrength: Double {
        switch self {
        case .amber, .crimson: return 0.42
        default: return 0.5
        }
    }

    /// The near-white the lower part of every screen settles into, faintly tinted by the theme.
    var base: UInt32 {
        switch self {
        case .porcelain: return 0xFBFBFB
        case .sage:      return 0xFBFCFA
        case .sky:       return 0xFBFDFD
        case .slate:     return 0xFBFBFC
        case .amber:     return 0xFEFCF9
        case .crimson:   return 0xFEFBFB
        }
    }

    /// The thin outline an input box gets when it's tapped: a deep shade of the theme's colour.
    var focus: UInt32 {
        switch self {
        case .porcelain: return 0x4A5560
        case .sage:      return 0x3F7A47
        case .sky:       return 0x2D7480
        case .slate:     return 0x4D5F73
        case .amber:     return 0x9A6418
        case .crimson:   return 0xA8443A
        }
    }

    /// The outline and faint tint of the email you're on in the list: a clear colour from the theme.
    /// Porcelain is grey, so it borrows the app's teal; the others use their own colour.
    var selection: UInt32 {
        switch self {
        case .porcelain: return 0x2E6B6A
        case .sage:      return 0x3F7A47
        case .sky:       return 0x2D7480
        case .slate:     return 0x3E6A9E
        case .amber:     return 0xB87318
        case .crimson:   return 0xB34A3F
        }
    }

    /// What actually shows: a paid theme falls back to Porcelain without Premium (the choice is kept for when it returns).
    static func effective(_ raw: String, premium: Bool) -> BackgroundTheme {
        let chosen = BackgroundTheme(rawValue: raw) ?? .porcelain
        return chosen.isPremium && !premium ? .porcelain : chosen
    }
}

/// The one Send button used everywhere: same size in every state, so nothing jumps.
/// Empty: quiet and clearly unavailable. Ready: the theme's deep colour. Sending: same colour with "Sending…".
struct SendButton: View {
    let enabled: Bool
    let sending: Bool
    var title: String = "Send"
    let action: () -> Void
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false

    var body: some View {
        let live = enabled || sending
        // The theme's own deep colour (slate on Porcelain, deep green on Sage…), not black.
        let accent = Color(hex: BackgroundTheme.effective(themeRaw, premium: premium).focus)
        Button(action: action) {
            HStack(spacing: 7) {
                if sending {
                    ProgressView().controlSize(.mini).tint(.white)
                    Text("Sending…")
                } else {
                    Text(title)
                    KeyCap("⌘↩", dark: live)
                }
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(live ? Color.white : Palette.ink3)
            .padding(.horizontal, 14)
            .frame(minWidth: 96)
            .frame(height: 34)
            .background(live ? accent : Palette.ink.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: live)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled || sending)
        .keyboardShortcut(.return, modifiers: .command)
        .help("Send (⌘↩)")
        .accessibilityLabel(sending ? "Sending" : "Send")
    }
}

/// A small square icon button with a soft hover, for secondary actions inside a box.
struct QuietIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink2)
                .frame(width: 34, height: 34)
                .background(hovering ? Palette.ink.opacity(0.06) : .clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The fill for every active or primary button (Write, Archive, Upgrade, the place you're in…):
/// the theme's own deep colour — slate on Porcelain, green on Sage — never black or blue.
struct AccentFill: View {
    var radius: CGFloat = 8
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(hex: BackgroundTheme.effective(themeRaw, premium: premium).focus))
    }
}

struct AccentCircle: View {
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    var body: some View {
        Circle().fill(Color(hex: BackgroundTheme.effective(themeRaw, premium: premium).focus))
    }
}

/// A keyboard shortcut shown on a button, in a small outlined key ("⌘K" style). Mac only.
struct KeyCap: View {
    let key: String
    var dark = false

    init(_ key: String, dark: Bool = false) {
        self.key = key
        self.dark = dark
    }

    var body: some View {
        #if os(macOS)
        Text(key)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(dark ? Color.white.opacity(0.85) : Palette.ink2)
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 17)
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(dark ? Color.white.opacity(0.45) : Palette.hairlineStrong, lineWidth: 1))
            .accessibilityHidden(true)
        #else
        EmptyView()
        #endif
    }
}

/// Every input box: a hairline at rest, and a thin (1pt) outline in the theme's colour while it's being typed in.
struct FocusOutline: ViewModifier {
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    let focused: Bool
    var radius: CGFloat = 8
    var rest: Color = Palette.hairline

    func body(content: Content) -> some View {
        let theme = BackgroundTheme.effective(themeRaw, premium: premium)
        content.overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(focused ? Color(hex: theme.focus) : rest, lineWidth: 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        )
    }
}

extension View {
    func focusOutline(_ focused: Bool, radius: CGFloat = 8, rest: Color = Palette.hairline) -> some View {
        modifier(FocusOutline(focused: focused, radius: radius, rest: rest))
    }
}

struct AppBackground: View {
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false
    /// Shows this theme instead of the saved one (the Premium sheet previews the colour you tapped).
    var preview: BackgroundTheme? = nil

    var body: some View {
        let theme = preview ?? BackgroundTheme.effective(themeRaw, premium: premium)
        ZStack {
            // Almost white everywhere…
            Color(hex: theme.base)
            // …with a gentle hint of the theme's colour at the very top, fading out along a slight angle.
            // About two-thirds of the old strength (the loudest themes a little less), gone a quarter of the way down,
            // so it reads as colour, not a wash, and never sits under what you read.
            LinearGradient(stops: [
                .init(color: Color(hex: theme.glow).opacity(theme.glowStrength), location: 0),
                .init(color: Color(hex: theme.stops.1).opacity(0.85), location: 0.14),
                .init(color: Color(hex: theme.base).opacity(0), location: 0.28),
            ], startPoint: UnitPoint(x: 0.62, y: 0), endPoint: UnitPoint(x: 0.38, y: 1))
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.3), value: theme)
    }
}

/// Settings › Appearance: six swatches; the five paid ones show a lock and open Plans without Premium.
struct ThemePicker: View {
    @Environment(MailboxModel.self) private var model
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    var onLocked: (BackgroundTheme) -> Void

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 10)]

    var body: some View {
        let current = BackgroundTheme.effective(themeRaw, premium: model.isPremium)
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(BackgroundTheme.allCases) { t in
                let locked = t.isPremium && !model.isPremium
                Button {
                    if locked { onLocked(t) } else { themeRaw = t.rawValue }
                } label: {
                    VStack(spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(LinearGradient(stops: [
                                    .init(color: Color(hex: t.glow).opacity(0.85), location: 0),
                                    .init(color: Color(hex: t.stops.1), location: 0.4),
                                    .init(color: Color(hex: t.base), location: 0.8),
                                ], startPoint: UnitPoint(x: 0.62, y: 0), endPoint: UnitPoint(x: 0.38, y: 1)))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(current == t ? Palette.ink : Palette.hairline, lineWidth: current == t ? 2 : 1))
                                .frame(height: 64)
                            if locked {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Palette.ink2)
                                    .padding(6)
                            } else if current == t {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Palette.ink)
                                    .padding(5)
                            }
                        }
                        Text(t.title)
                            .font(.system(size: 13, weight: current == t ? .semibold : .regular))
                            .foregroundStyle(locked ? Palette.ink2 : Palette.ink)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(locked ? "\(t.title), Premium" : t.title)
                .accessibilityAddTraits(current == t ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// Frosted glass panel: blurred, see-through white with a fine white edge and a long soft shadow.
    func glass(_ radius: CGFloat = 8, opacity: Double = 0.6) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background(.ultraThinMaterial, in: shape)
            .background(Color.white.opacity(opacity), in: shape)
            .overlay(shape.strokeBorder(Color(hex: 0x111617).opacity(0.12), lineWidth: 1))
            .shadow(color: Color(hex: 0x102828).opacity(0.10), radius: 16, y: 10)
    }
}

/// The app's own drawn icons (Resources/Assets.xcassets, mb-*), tinted like SF Symbols.
struct Glyph: View {
    let name: String
    var size: CGFloat = 17

    init(_ name: String, size: CGFloat = 17) { self.name = name; self.size = size }

    var body: some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Shows the custom icon where one replaces an SF Symbol, otherwise the SF Symbol.
struct AppSymbol: View {
    let symbol: String
    var size: CGFloat = 17
    var weight: Font.Weight = .medium

    static func custom(for symbol: String) -> String? {
        switch symbol {
        case "tray", "tray.fill": return "mb-inbox"
        case "creditcard", "creditcard.fill": return "mb-banking"
        case "paperclip": return "mb-attachment"
        default: return nil
        }
    }

    var body: some View {
        if let name = Self.custom(for: symbol) {
            Glyph(name, size: size * 1.15)
        } else {
            Image(systemName: symbol).font(.system(size: size, weight: weight))
        }
    }
}

// MARK: - Motion (always gentle; Reduce Motion turns movement into simple fades)

/// Rows of a menu arrive one after another, rising slightly — like a menu unfolding.
struct StaggeredAppear: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 6)
            .onAppear {
                // A plain ease-out (no spring), so items glide in and settle without bouncing.
                withAnimation(.easeOut(duration: 0.32).delay(0.06 + Double(index) * 0.03)) { shown = true }
            }
    }
}

extension View {
    func staggered(_ index: Int) -> some View { modifier(StaggeredAppear(index: index)) }
}

/// Buttons give a little under the finger and spring back.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Mac: clicking anywhere outside a sheet closes it (iPhone sheets already close with a swipe down).
#if os(macOS)
/// Every Mailbox sheet on the Mac gets the same gentle corner as the app's cards and panels (12pt, continuous),
/// instead of the very round corners newer macOS gives sheets, with a fine edge and the system shadow.
enum SheetCorners {
    static let radius: CGFloat = 12

    static func apply(to window: NSWindow) {
        guard window.sheetParent != nil, let frame = window.contentView?.superview else { return }
        frame.wantsLayer = true
        guard let layer = frame.layer, layer.cornerRadius != radius else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.borderWidth = 1
        layer.borderColor = NSColor(calibratedWhite: 0, alpha: 0.12).cgColor
        // The content keeps its own background; behind it, plain white so nothing shows through.
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.backgroundColor = NSColor.white.cgColor
        window.invalidateShadow()
    }
}
#endif

// MARK: Closing a sheet or the Mac's own panel

/// What "close" means for the view showing now: the Mac panel's own close when it's in one, else the system's dismiss.
struct SheetCloseOverride {
    let run: () -> Void
}

private struct SheetCloseOverrideKey: EnvironmentKey {
    static let defaultValue: SheetCloseOverride? = nil
}

extension EnvironmentValues {
    var sheetCloseOverride: SheetCloseOverride? {
        get { self[SheetCloseOverrideKey.self] }
        set { self[SheetCloseOverrideKey.self] = newValue }
    }
}

/// Use like `@Environment(\.dismiss)`: closes a system sheet or a Mac panel alike.
@propertyWrapper
struct SheetDismiss: DynamicProperty {
    @Environment(\.dismiss) private var system
    @Environment(\.sheetCloseOverride) private var override
    var wrappedValue: SheetDismiss { self }
    func callAsFunction() {
        if let override { override.run() } else { system() }
    }
}

extension View {
    /// On the Mac: a panel drawn by Mailbox inside the window, with the app's own 12 pt corners
    /// (system sheets on macOS have very round corners that don't match the app). On iPhone: a normal sheet.
    func macPanel<Item: Identifiable, Panel: View>(item: Binding<Item?>, width: CGFloat = 600, height: CGFloat = 640,
                                                    @ViewBuilder content: @escaping (Item) -> Panel) -> some View {
        #if os(macOS)
        self.overlay {
            if let value = item.wrappedValue {
                MacPanelHost(width: width, height: height, close: { item.wrappedValue = nil }) { content(value) }
                    .id(value.id)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: item.wrappedValue == nil)
        #else
        self.sheet(item: item) { content($0).dismissOnOutsideClick() }
        #endif
    }
}

#if os(macOS)
struct MacPanelHost<Panel: View>: View {
    let width: CGFloat
    let height: CGFloat
    let close: () -> Void
    @ViewBuilder let content: () -> Panel

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Dim the window; a click outside the panel closes it, like the sheets did.
                Color.black.opacity(0.18)
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                content()
                    .environment(\.sheetCloseOverride, SheetCloseOverride(run: close))
                    .frame(width: min(width, geo.size.width - 48), height: min(height, geo.size.height - 48))
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: SheetCorners.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: SheetCorners.radius, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 24, y: 12)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
#endif

struct DismissOnOutsideClick: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @State private var monitor: Any?
    @State private var window: NSWindow?
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .environment(\.sheetCloseOverride, nil)
            .background(WindowReader { w in
                window = w
                if let w { SheetCorners.apply(to: w) }
            })
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                    // A click in the window this sheet is attached to (not in the sheet itself) closes it.
                    if let me = window, let clicked = event.window, clicked !== me, clicked.attachedSheet === me {
                        dismiss()
                        return nil
                    }
                    return event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
        #else
        content
        #endif
    }
}

#if os(macOS)
/// Finds the window a view lives in.
struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { found(v.window) }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { found(nsView.window) }
    }
}
#endif

extension View {
    func dismissOnOutsideClick() -> some View { modifier(DismissOnOutsideClick()) }
}

/// A small ring that fills as this month's free summaries are used (grey track, blue fill).
struct UsageRing: View {
    let fraction: CGFloat
    var size: CGFloat = 16
    @AppStorage(BackgroundTheme.storageKey) private var themeRaw = BackgroundTheme.porcelain.rawValue
    @AppStorage("mailboxPremium") private var premium = false

    var body: some View {
        // Blends with the theme: a soft track and a fill in the theme's own deep colour.
        let theme = BackgroundTheme.effective(themeRaw, premium: premium)
        ZStack {
            Circle().stroke(Color(hex: theme.focus).opacity(0.18), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.02, min(1, fraction)))
                .stroke(fraction >= 0.9 ? Palette.snoozeInk : Color(hex: theme.focus),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: fraction)
        .accessibilityElement()
        .accessibilityLabel("\(Int(fraction * 100)) percent of free summaries used")
    }
}

/// One look for every bottom sheet and settings form.
extension View {
    /// Sheet size: opens at `height` (tall enough for its content) with full height a drag away,
    /// or straight to full height when nil. Always shows the grabber.
    func sheetSize(_ height: CGFloat?) -> some View {
        self
            .presentationDetents(height.map { [.height($0), .large] } ?? [.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(12)
    }

    /// Settings-style forms and lists on the app's own background instead of system grey.
    func mailboxForm() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(AppBackground())
    }
}

enum Metrics {
    /// Minimum comfortable tap target.
    static let tap: CGFloat = 48
    static let pill: CGFloat = 56
    static let gutter: CGFloat = 20
    static let radius: CGFloat = 8
}

extension MailFolder {
    var symbol: String {
        switch self {
        case .inbox: return "tray.fill"
        case .later: return "clock.fill"
        case .newsletters: return "newspaper.fill"
        case .noise: return "tray.2.fill"
        case .archive: return "checkmark.circle.fill"
        case .spam: return "flag.fill"
        case .trash: return "trash.fill"
        case .sent: return "paperplane.fill"
        }
    }

    /// One icon family: outline everywhere, filled only for the place you are.
    var symbolOutline: String {
        switch self {
        case .inbox: return "tray"
        case .later: return "clock"
        case .newsletters: return "newspaper"
        case .noise: return "square.stack.3d.up"
        case .archive: return "archivebox"
        case .spam: return "flag"
        case .trash: return "trash"
        case .sent: return "paperplane"
        }
    }

    var symbolFilled: String {
        switch self {
        case .inbox: return "tray.fill"
        case .later: return "clock.fill"
        case .newsletters: return "newspaper.fill"
        case .noise: return "square.stack.3d.up.fill"
        case .archive: return "archivebox.fill"
        case .spam: return "flag.fill"
        case .trash: return "trash.fill"
        case .sent: return "paperplane.fill"
        }
    }
}

extension MailCategory {
    /// Short label for chips.
    var shortTitle: String {
        switch self {
        case .alert: return "Alerts"
        case .everyday: return "Other"
        default: return title
        }
    }

    var symbol: String {
        switch self {
        case .important: return "star.fill"
        case .alert: return "creditcard.fill"
        case .everyday: return "bubble.left.and.bubble.right.fill"
        case .newsletter: return "newspaper.fill"
        case .promotion: return "tag.fill"
        case .receipt: return "bag.fill"
        case .spam: return "flag.fill"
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
        case .primary: AccentFill(radius: 8)   // the theme's colour, like every main button
        case .secondary: Palette.sunk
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
        let pair = Avatar.pairs[Int(key % UInt32(Avatar.pairs.count))]
        return Text(address.initials)
            .font(.system(size: size * 0.34, weight: .bold))
            .foregroundStyle(pair.1)
            .frame(width: size, height: size)
            .background(pair.0, in: Circle())
            .accessibilityHidden(true)
    }

    /// Soft tint + matching dark initials, steady per sender.
    static let pairs: [(Color, Color)] = [
        (Color(hex: 0xE3EBFD), Color(hex: 0x1F4FB8)), (Color(hex: 0xE1F2E7), Color(hex: 0x1F6B3B)),
        (Color(hex: 0xF1EAE2), Color(hex: 0x7A4E22)), (Color(hex: 0xEEE7FB), Color(hex: 0x5B3BB0)),
        (Color(hex: 0xFBE9DE), Color(hex: 0x9A4314)), (Color(hex: 0xE0F2F1), Color(hex: 0x1D6B66)),
    ]

    private var key: UInt32 {
        address.address.lowercased().unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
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
                        .background(selected ? Palette.cream.opacity(0.25) : color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .foregroundStyle(selected ? Palette.cream : color)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .foregroundStyle(selected ? Palette.cream : Palette.ink)
            .background { if selected { AccentFill(radius: 8) } else { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.raised) } }
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(selected ? .clear : Palette.hairlineStrong, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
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

/// The app mark drawn in code (onboarding): the app icon's grey gradient with a black
/// envelope that runs off the right edge.
struct AppMark: View {
    var size: CGFloat = 72

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        ZStack {
            LinearGradient(colors: [Color(hex: 0xF8F8F6), Color(hex: 0xE2E7E6)],
                           startPoint: UnitPoint(x: 0.9, y: 0), endPoint: UnitPoint(x: 0.2, y: 1))
            RadialGradient(colors: [Color(hex: 0xB4C2BF).opacity(0.65), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: size * 0.75)
            Canvas { ctx, sz in
                let u = sz.width / 1024
                var p = Path()
                p.addRect(CGRect(x: 300 * u, y: 232 * u, width: 920 * u, height: 600 * u))
                p.move(to: CGPoint(x: 300 * u, y: 232 * u))
                p.addLine(to: CGPoint(x: 760 * u, y: 560 * u))
                p.addLine(to: CGPoint(x: 1220 * u, y: 232 * u))
                ctx.stroke(p, with: .color(Palette.ink), style: StrokeStyle(lineWidth: 62 * u, lineJoin: .miter))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.ink.opacity(0.08)))
        .shadow(color: Color(hex: 0x102828).opacity(0.18), radius: size * 0.12, y: size * 0.05)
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
        .padding(.trailing, text.isEmpty ? 16 : 0)
        // Fully round, like every search field in the app.
        .background(Palette.raised, in: Capsule())
        .focusOutline(focused, radius: 24, rest: Palette.hairlineStrong)
    }
}

/// Something the person has to act on. Connection blips never become one of these.
struct SyncProblem: Equatable {
    var title: String
    var detail: String?
    var fixInSettings: Bool
}

/// A calm white card, shown only when there's something to do.
struct ProblemBanner: View {
    let problem: SyncProblem
    let fix: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: problem.fixInSettings ? "exclamationmark.circle" : "arrow.uturn.backward.circle")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Tone.bad.ink)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(problem.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Tone.bad.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = problem.detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Tone.bad.ink.opacity(0.8)).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if problem.fixInSettings {
                Button(action: fix) {
                    Text("Fix").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Tone.bad.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(PressableStyle())
            } else {
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Tone.bad.ink)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.vertical, 10).padding(.leading, 12).padding(.trailing, 10)
        .toneBlock(.bad, radius: 7)
        .padding(.horizontal, Metrics.gutter)
        .padding(.bottom, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// One quiet grey line when the server has been out of reach for a while. Tap to check again.
struct OfflineLine: View {
    static let key = "showOfflineNotice"
    @Environment(MailboxModel.self) private var model

    var body: some View {
        Button { Task { await model.refresh() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "wifi.slash").font(.system(size: 11, weight: .semibold))
                Text(label).font(.system(size: 12.5, weight: .medium))
                if model.isSyncing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.blue)
                }
            }
            .foregroundStyle(Palette.ink2)
            .frame(height: 28)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label). Check again")
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
        .transition(.opacity)
    }

    private var label: String {
        guard let last = model.lastSync else { return "Offline · trying again" }
        let when = Calendar.current.isDateInToday(last)
            ? last.formatted(date: .omitted, time: .shortened)
            : last.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return "Offline · last checked \(when)"
    }
}


/// A small, calm colour per account (by the account's colour index).
enum AccountColor {
    private static let tones: [UInt32] = [0x2E6B6A, 0xB0632A, 0x5B57A8, 0x9E3D5E, 0x3D6FA8, 0x6B7A2E]
    static func of(_ account: MailAccount?) -> Color {
        Color(hex: tones[abs(account?.colorIndex ?? 0) % tones.count])
    }
}
