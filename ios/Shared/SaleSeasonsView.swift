import SwiftUI
import MailboxCore

/// Which seasons are on, and where their sale emails go (Settings › Filtering › Sale seasons).
enum SaleSeasonsSetting {
    static let destinationKey = "saleSeasonsDestination"
    static func key(_ s: SaleSeason) -> String { "saleSeason.\(s.id)" }

    static func isOn(_ s: SaleSeason) -> Bool {
        UserDefaults.standard.object(forKey: key(s)) as? Bool ?? s.onByDefault
    }

    /// "noise" (default) or "later" (back in one go the day after the season ends).
    static var toLater: Bool { UserDefaults.standard.string(forKey: destinationKey) == "later" }

    /// The season on right now among those turned on, for the region in Settings.
    static func active(at date: Date = Date()) -> SaleSeason? {
        SaleCalendar.active(at: date, region: SaleCalendar.region, isOn: isOn)
    }
}

extension MailMessage {
    /// A sale or promotion, as far as these words go: what Sale seasons moves out of the Inbox.
    var looksLikeSale: Bool {
        let t = (subject + " " + snippet).lowercased()
        let words = ["% off", "black friday", "cyber monday", "gift guide", "holiday sale", "doorbuster", "sale", "deal",
                     "save up to", "limited time", "early access", "exclusive offer", "shop now", "free shipping", "coupon",
                     "promo code", "last chance", "ends tonight", "off everything", "gift ideas", "boxing day", "clearance"]
        return words.contains { t.contains($0) } || (isBulk && (category == .promotion || category == .newsletter || category == .everyday))
    }
}

struct SaleSeasonsView: View {
    @AppStorage(SaleCalendar.regionKey) private var regionRaw = SaleRegion.device.rawValue
    @AppStorage(SaleSeasonsSetting.destinationKey) private var destination = "noise"
    @State private var tick = 0

    private var region: SaleRegion { SaleRegion(rawValue: regionRaw) ?? .us }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Shops send far more email around big sale days. Turn on a season to keep the sales out of your Inbox.")
                    .font(.system(size: 16)).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)

                card {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Tone.good.ink)
                                .frame(width: 28, height: 28)
                                .background(Tone.good.fill(), in: Circle())
                            Text("Always stays where it is").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        }
                        FlowLayout(spacing: 8) {
                            ForEach(["People", "Receipts", "Shipping", "Login codes", "Your rules"], id: \.self) { t in
                                Text(t).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Palette.ink)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(Palette.ink.opacity(0.06), in: Capsule())
                            }
                        }
                    }
                }
                .padding(.top, 24)

                heading("During a season")
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sale emails go to").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        Picker("Sale emails go to", selection: $destination) {
                            Text("Noise").tag("noise")
                            Text("Later, when it ends").tag("later")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text("Later brings them back in one go the day after the season ends, so you can still shop the leftovers.")
                            .font(.system(size: 13)).foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                heading("Seasons")
                NavigationLink { RegionPicker() } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Region").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text("Seasons and dates follow your region").font(.system(size: 13)).foregroundStyle(Palette.ink2)
                        }
                        Spacer()
                        Text(region.title).font(.system(size: 15)).foregroundStyle(Palette.ink2)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
                    }
                    .padding(16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 12)

                VStack(spacing: 0) {
                    let seasons = SaleCalendar.seasons(for: region)
                    ForEach(Array(seasons.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Divider().overlay(Palette.hairline) }
                        Toggle(isOn: Binding(get: { _ = tick; return SaleSeasonsSetting.isOn(s) },
                                             set: { UserDefaults.standard.set($0, forKey: SaleSeasonsSetting.key(s)); tick += 1 })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                                Text(s.dateLine() + (s.contains(Date()) ? " · on now" : ""))
                                    .font(.system(size: 13)).foregroundStyle(Palette.ink2)
                            }
                        }
                        .tint(Palette.blue)
                        .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 16)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.chrome)
        .navigationTitle("Sale seasons")
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.system(.title3, weight: .bold)).foregroundStyle(Palette.ink)
            .padding(.top, 32).padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
    }
}

/// Sale seasons › Region: United States first, then A to Z.
struct RegionPicker: View {
    @AppStorage(SaleCalendar.regionKey) private var regionRaw = SaleRegion.device.rawValue
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sale days differ by country. Pick yours and the seasons and dates change to match. Set from your device the first time.")
                    .font(.system(size: 16)).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 24)
                VStack(spacing: 0) {
                    let list = [SaleRegion.us] + SaleRegion.allCases.filter { $0 != .us }.sorted { $0.title < $1.title }
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider().overlay(Palette.hairline) }
                        Button { regionRaw = r.rawValue; dismiss() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).font(.system(size: 16, weight: r.rawValue == regionRaw ? .semibold : .regular))
                                        .foregroundStyle(Palette.ink)
                                    if let adds = r.adds {
                                        Text(adds).font(.system(size: 13)).foregroundStyle(Palette.ink2)
                                    }
                                }
                                Spacer()
                                if r.rawValue == regionRaw {
                                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.blue)
                                        .accessibilityLabel("Selected")
                                }
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.chrome)
        .navigationTitle("Region")
    }
}

/// The calm note at the top of Noise while a season is on.
/// The sale season said in one quiet line under Noise's filters: "Black Friday: sale emails come here until Dec 2 · Change".
struct SaleSeasonLine: View {
    let season: SaleSeason
    var onChange: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2)
                .accessibilityHidden(true)
            (Text(season.title).fontWeight(.semibold).foregroundColor(Palette.ink)
             + Text(SaleSeasonsSetting.toLater ? " · sale emails wait in Later until \(endDay)" : " · sale emails come here until \(endDay)"))
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink2)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button("Change", action: onChange)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .buttonStyle(.plain)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
        }
    }

    private var endDay: String {
        guard let w = season.next(after: Date()) else { return "it ends" }
        return w.end.addingTimeInterval(-1).formatted(.dateTime.month(.abbreviated).day())
    }
}

struct SaleSeasonNote: View {
    let season: SaleSeason
    var onChange: () -> Void

    var body: some View {
        // Calm, like the rest of the app: ink and grey on white, no orange.
        HStack(spacing: 10) {
            Image(systemName: "calendar").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink2)
            VStack(alignment: .leading, spacing: 1) {
                Text(season.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                Text(SaleSeasonsSetting.toLater ? "Sale emails wait in Later until \(endDay) is over."
                                                : "Sale emails come here until \(endDay).")
                    .font(.system(size: 12.5)).foregroundStyle(Palette.ink2)
            }
            Spacer(minLength: 8)
            Button("Change", action: onChange)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Palette.ink2)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))
    }

    private var endDay: String {
        guard let w = season.next(after: Date()) else { return "it ends" }
        return w.end.addingTimeInterval(-1).formatted(.dateTime.month(.abbreviated).day())
    }
}
