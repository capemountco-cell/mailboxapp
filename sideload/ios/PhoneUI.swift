import SwiftUI

/// Colours and small building blocks shared by the setup steps and the home screen.
enum Theme {
    static let ink = Color(red: 0.063, green: 0.078, blue: 0.094)        // #101418
    static let ink2 = Color(red: 0.353, green: 0.392, blue: 0.439)       // #5A6470
    static let ink3 = Color(red: 0.420, green: 0.455, blue: 0.502)       // #6B7480
    static let page = Color(red: 0.957, green: 0.961, blue: 0.969)       // #F4F5F7
    static let hairline = Color(red: 0.863, green: 0.878, blue: 0.890)
    static let edge = Color(red: 0.804, green: 0.827, blue: 0.831)
    static let slate = Color(red: 0.184, green: 0.290, blue: 0.427)      // #2F4A6D, the one accent
    static let tint = Color(red: 0.933, green: 0.949, blue: 0.969)       // #EEF2F7
    static let track = Color(red: 0.933, green: 0.941, blue: 0.953)      // #EEF0F3
    static let good = Color(red: 0.165, green: 0.478, blue: 0.282)       // #2A7A48
    static let warn = Color(red: 0.604, green: 0.306, blue: 0.110)       // #9A4E1C
    static let bad = Color(red: 0.549, green: 0.165, blue: 0.122)
    static let wait = Color(red: 0.45, green: 0.34, blue: 0.06)
}

/// The main action on a screen: full width, filled.
struct PrimaryButton: View {
    let title: String
    var working = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if working { ProgressView().tint(.white) }
                Text(title).font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.slate.opacity(enabled ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// A second choice: full width, outlined.
struct SecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.edge))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A small outlined button, for actions inside a card.
struct SmallButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.edge))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A plain text link, for "skip" and similar.
struct TextLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.slate)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
    }
}

/// "1, 2, 3" instructions.
struct NumberedSteps: View {
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Theme.slate, in: Circle())
                    Text(item)
                        .font(.system(size: 15.5))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 3)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// One line saying how something stands: done, waiting, or a problem.
struct StatusLine: View {
    enum Kind { case good, waiting, bad }
    let kind: Kind
    let text: String

    private var tone: Color {
        switch kind {
        case .good: Theme.good
        case .waiting: Theme.wait
        case .bad: Theme.bad
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            switch kind {
            case .good: Image(systemName: "checkmark.circle.fill").font(.system(size: 18))
            case .waiting: ProgressView().tint(tone).frame(width: 18, height: 18)
            case .bad: Image(systemName: "exclamationmark.circle.fill").font(.system(size: 18))
            }
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(tone)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A message box after something happened, with an optional close button.
struct Notice: View {
    let good: Bool
    let title: String
    let detail: String
    var onClose: (() -> Void)? = nil

    var body: some View {
        let tone = good ? Theme.good : Theme.bad
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: good ? "checkmark.circle" : "exclamationmark.circle").font(.system(size: 18, weight: .medium))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15.5, weight: .semibold))
                Text(detail).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)) }
                    .buttonStyle(.plain)
                    .frame(width: 32, height: 32, alignment: .topTrailing)
                    .accessibilityLabel("Close")
            }
        }
        .foregroundStyle(tone)
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tone.opacity(0.35)))
    }
}

/// The top of each setup step: an icon, a title and why the step is needed.
struct StepHeader: View {
    let icon: String
    let title: String
    let why: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.slate)
                .frame(width: 56, height: 56)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline))
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(why)
                .font(.system(size: 16))
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A white rounded card for the home screen.
struct HomeCard<Content: View>: View {
    var centered = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 18) { content }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Theme.ink.opacity(0.06), radius: 3, y: 1)
    }
}

/// The big filled button on the home screen.
struct BigButton: View {
    let title: String
    let icon: String?
    var working = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if working { ProgressView().tint(.white) }
                else if let icon { Image(systemName: icon).font(.system(size: 18, weight: .semibold)) }
                Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Theme.slate, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(working)
    }
}

/// An app's icon in a rounded tile: its real icon when there is one, else its first letter, or
/// a symbol.
struct IconTile: View {
    let image: UIImage?
    let letter: String?
    let size: CGFloat
    let systemImage: String?
    var filled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let letter {
                Text(letter.uppercased())
                    .font(.system(size: size * 0.4, weight: .bold))
                    .foregroundStyle(Theme.slate)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.tint)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(filled ? .white : Theme.slate)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(filled ? Theme.slate : .white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .shadow(color: Theme.ink.opacity(image != nil || size > 60 ? 0.14 : 0), radius: size > 60 ? 9 : 2, y: size > 60 ? 4 : 1)
        .accessibilityHidden(true)
    }
}
