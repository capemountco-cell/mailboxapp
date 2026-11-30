import SwiftUI
import PhotosUI
import MailboxCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Profile photos for your own accounts, kept on this device (small JPEGs in the app's settings).
enum ProfilePhoto {
    static func key(_ accountID: String) -> String { "profilePhoto." + accountID }

    /// Shrinks any picked image to a 256-point square JPEG so it stays tiny.
    static func prepared(_ data: Data) -> Data? {
        let side: CGFloat = 256
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        let scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let out = renderer.image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        return out.jpegData(compressionQuality: 0.85)
        #else
        guard let image = NSImage(data: data) else { return nil }
        let scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let out = NSImage(size: CGSize(width: side, height: side))
        out.lockFocus()
        image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        out.unlockFocus()
        guard let tiff = out.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        #endif
    }
}

/// One look for your account everywhere (top bar, account menu, Settings):
/// your photo if you've set one, otherwise your initial on the account's colour.
struct AccountAvatar: View {
    let account: MailAccount?
    var size: CGFloat = 26
    /// Shown when there's no single account (e.g. "All accounts").
    var fallbackInitial: String = "A"
    @AppStorage private var photo: Data?

    init(account: MailAccount?, size: CGFloat = 26, fallbackInitial: String = "A") {
        self.account = account
        self.size = size
        self.fallbackInitial = fallbackInitial
        _photo = AppStorage(ProfilePhoto.key(account?.id ?? "none"))
    }

    private var initial: String {
        guard let a = account else { return fallbackInitial }
        let name = a.displayName.isEmpty ? a.email : a.displayName
        return String(name.prefix(1)).uppercased()
    }

    var body: some View {
        Group {
            if let photo, let image = Self.image(photo) {
                image.resizable().scaledToFill()
            } else {
                Text(initial)
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(account.map { AccountColor.of($0) } ?? Palette.ink)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
        .accessibilityHidden(true)
    }

    static func image(_ data: Data) -> Image? {
        #if canImport(UIKit)
        UIImage(data: data).map { Image(uiImage: $0) }
        #else
        NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}

/// Settings: the avatar with "Change photo" / "Remove photo" for one account.
struct AccountPhotoEditor: View {
    let account: MailAccount
    @AppStorage private var photo: Data?
    @State private var item: PhotosPickerItem?

    init(account: MailAccount) {
        self.account = account
        _photo = AppStorage(ProfilePhoto.key(account.id))
    }

    var body: some View {
        // Tap the picture to choose a photo; a small "Remove" appears once one is set.
        VStack(spacing: 4) {
            PhotosPicker(selection: $item, matching: .images) {
                AccountAvatar(account: account, size: 40)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 16, height: 16)
                            .background(Color.white, in: Circle())
                            .overlay(Circle().strokeBorder(Palette.hairline))
                            .offset(x: 2, y: 2)
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(photo == nil ? "Add a profile photo" : "Change profile photo")
            .accessibilityLabel(photo == nil ? "Add a profile photo for \(account.email)" : "Change profile photo for \(account.email)")
            if photo != nil {
                Button("Remove") { photo = nil }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.ink2)
                    .buttonStyle(.plain)
            }
        }
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self), let small = ProfilePhoto.prepared(data) {
                    photo = small
                }
                item = nil
            }
        }
    }
}
