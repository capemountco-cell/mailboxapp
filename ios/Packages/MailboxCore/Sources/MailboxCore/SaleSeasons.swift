import Foundation

/// Big sale days by country: the weeks when shops send far more email. Worked out from the calendar on the
/// device (Easter, "the fourth Thursday of November"…); nothing is downloaded.
public enum SaleRegion: String, CaseIterable, Codable, Sendable, Identifiable {
    case us, au, br, ca, fr, de, `in`, ie, it, jp, mx, uk
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .us: return "United States"
        case .au: return "Australia"
        case .br: return "Brazil"
        case .ca: return "Canada"
        case .fr: return "France"
        case .de: return "Germany"
        case .in: return "India"
        case .ie: return "Ireland"
        case .it: return "Italy"
        case .jp: return "Japan"
        case .mx: return "Mexico"
        case .uk: return "United Kingdom"
        }
    }

    /// What this region adds, shown under its name in the picker.
    public var adds: String? {
        switch self {
        case .us: return nil
        case .au: return "Adds Click Frenzy and end-of-financial-year sales"
        case .br: return "Adds Black Friday month and Dia das Mães"
        case .ca: return "Adds Boxing Day week"
        case .fr: return "Adds Les Soldes in January and summer"
        case .de: return "Adds summer and winter sales"
        case .in: return "Adds Diwali and festive sales"
        case .ie: return "Adds St Stephen’s Day; Mother’s Day in March"
        case .it: return "Adds saldi in January and July"
        case .jp: return "Adds New Year fukubukuro sales"
        case .mx: return "Adds El Buen Fin"
        case .uk: return "Adds Boxing Day; Mothering Sunday in March"
        }
    }

    /// The device's own region, else the United States.
    public static var device: SaleRegion {
        let code = (Locale.current.region?.identifier ?? "US").lowercased()
        switch code {
        case "gb": return .uk
        case "nz": return .au
        default: return SaleRegion(rawValue: code) ?? .us
        }
    }
}

public struct SaleSeason: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// On until turned off (the late-November to early-January ones), or off until turned on.
    public let onByDefault: Bool
    /// When this season runs in a given year (it may end in the next year).
    let window: @Sendable (Int) -> DateInterval?

    public static func == (a: SaleSeason, b: SaleSeason) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }

    /// The run of this season that's on now or comes next.
    public func next(after date: Date, calendar: Calendar = .current) -> DateInterval? {
        let y = calendar.component(.year, from: date)
        for year in [y - 1, y, y + 1] {
            if let w = window(year), w.end > date { return w }
        }
        return nil
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard let w = next(after: date, calendar: calendar) else { return false }
        return w.start <= date && date < w.end
    }

    /// "Nov 20 – Dec 2", "Mar 22 – Apr 5, 2027" (year shown when it isn't this year).
    public func dateLine(now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let w = next(after: now, calendar: calendar) else { return "" }
        let last = w.end.addingTimeInterval(-1)
        let thisYear = calendar.component(.year, from: now)
        let showYear = calendar.component(.year, from: last) != thisYear && calendar.component(.year, from: w.start) != thisYear
        let f: (Date) -> String = { $0.formatted(.dateTime.month(.abbreviated).day()) }
        var s = "\(f(w.start)) – \(f(last))"
        if showYear { s += ", \(calendar.component(.year, from: last))" }
        return s
    }
}

public enum SaleCalendar {
    public static let regionKey = "saleRegion"

    /// The region picked in Settings › Sale seasons, else the device's.
    public static var region: SaleRegion {
        UserDefaults.standard.string(forKey: regionKey).flatMap(SaleRegion.init(rawValue:)) ?? .device
    }

    public static func seasons(for region: SaleRegion) -> [SaleSeason] {
        var list: [SaleSeason] = []
        switch region {
        case .br:
            list.append(season("blackfriday", "Black Friday month", on: true) { y in range(y, 11, 1, y, 12, 1) })
        case .mx:
            list.append(season("buenfin", "El Buen Fin", on: true) { y in
                guard let mon = nth(3, weekday: 2, month: 11, year: y) else { return nil }
                return days(mon.addingTimeInterval(-3 * 86_400), 4)
            })
            list.append(cyber5(on: true))
        case .au:
            list.append(season("clickfrenzy", "Click Frenzy", on: true) { y in
                guard let tue = nth(2, weekday: 3, month: 11, year: y) else { return nil }
                return days(tue, 3)
            })
            list.append(cyber5(on: true))
        default:
            list.append(cyber5(on: true))
        }
        if region != .br {
            list.append(season("holiday", "Holiday gift season", on: true) { y in
                guard let bf = blackFriday(y) else { return nil }
                return between(bf.addingTimeInterval(6 * 86_400), date(y, 12, 25))
            })
        }
        let boxing = [.uk, .ca, .au, .ie].contains(region)
        list.append(season("aftersales", region == .ie ? "St Stephen’s Day & New Year sales" : (boxing ? "Boxing Day & New Year sales" : "After-Christmas & New Year sales"), on: true) { y in
            range(y, 12, 26, y + 1, 1, 3)
        })
        switch region {
        case .fr:
            list.append(season("soldes-winter", "Les Soldes d’hiver", on: false) { y in
                guard let wed = nth(2, weekday: 4, month: 1, year: y) else { return nil }
                return days(wed, 28)
            })
            list.append(season("soldes-summer", "Les Soldes d’été", on: false) { y in
                guard let wed = last(weekday: 4, month: 6, year: y) else { return nil }
                return days(wed, 28)
            })
        case .de:
            list.append(season("winter-sale", "Winter sales", on: false) { y in range(y, 1, 20, y, 2, 11) })
            list.append(season("summer-sale", "Summer sales", on: false) { y in range(y, 7, 20, y, 8, 11) })
        case .it:
            list.append(season("saldi-winter", "Saldi invernali", on: false) { y in
                guard let sat = nth(1, weekday: 7, month: 1, year: y) else { return nil }
                return days(sat, 42)
            })
            list.append(season("saldi-summer", "Saldi estivi", on: false) { y in
                guard let sat = nth(1, weekday: 7, month: 7, year: y) else { return nil }
                return days(sat, 42)
            })
        case .jp:
            list.append(season("fukubukuro", "New Year fukubukuro", on: false) { y in range(y, 1, 1, y, 1, 6) })
        case .in:
            list.append(season("diwali", "Diwali & festive sales", on: true) { y in
                guard let d = diwali(y) else { return nil }
                return between(d.addingTimeInterval(-21 * 86_400), d.addingTimeInterval(86_400))
            })
        default: break
        }
        if region != .jp && region != .in {
            list.append(season("valentines", "Valentine’s Day", on: false) { y in range(y, 2, 1, y, 2, 15) })
        }
        if region != .jp && region != .in {
            list.append(season("easter", "Easter", on: false) { y in
                guard let e = easter(y) else { return nil }
                return between(e.addingTimeInterval(-14 * 86_400), e.addingTimeInterval(86_400))
            })
        }
        list.append(season("mothers", region == .uk || region == .ie ? "Mothering Sunday" : "Mother’s Day", on: false) { y in
            guard let m = mothersDay(region, y) else { return nil }
            return between(m.addingTimeInterval(-10 * 86_400), m.addingTimeInterval(86_400))
        })
        list.append(season("fathers", "Father’s Day", on: false) { y in
            guard let f = fathersDay(region, y) else { return nil }
            return between(f.addingTimeInterval(-10 * 86_400), f.addingTimeInterval(86_400))
        })
        if region == .au {
            list.append(season("eofy", "End-of-financial-year sales", on: false) { y in range(y, 6, 1, y, 7, 1) })
        }
        list.append(season("summer", "Summer sales & Prime Day", on: false) { y in range(y, 7, 7, y, 7, 19) })
        if region != .au && region != .jp && region != .in && region != .br {
            list.append(season("school", "Back to school", on: false) { y in range(y, 8, 1, y, 9, 1) })
        }
        return list
    }

    /// The season on right now among the ones turned on, if any.
    public static func active(at date: Date, region: SaleRegion, isOn: (SaleSeason) -> Bool) -> SaleSeason? {
        seasons(for: region).first { isOn($0) && $0.contains(date) }
    }

    /// Any of the region's seasons, on or off (for rules that run "during any sale season").
    public static func anySeason(at date: Date, region: SaleRegion) -> Bool {
        seasons(for: region).contains { $0.contains(date) }
    }

    // MARK: Dates

    private static var cal: Calendar { Calendar.current }

    private static func season(_ id: String, _ title: String, on: Bool, _ w: @escaping @Sendable (Int) -> DateInterval?) -> SaleSeason {
        SaleSeason(id: id, title: title, onByDefault: on, window: w)
    }

    /// The week before Black Friday through the Tuesday after Cyber Monday.
    private static func cyber5(on: Bool) -> SaleSeason {
        season("cyber", "Black Friday to Cyber Monday", on: on) { y in
            guard let bf = blackFriday(y) else { return nil }
            return between(bf.addingTimeInterval(-7 * 86_400), bf.addingTimeInterval(6 * 86_400))
        }
    }

    static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) ?? Date.distantPast
    }

    private static func range(_ y1: Int, _ m1: Int, _ d1: Int, _ y2: Int, _ m2: Int, _ d2: Int) -> DateInterval? {
        between(date(y1, m1, d1), date(y2, m2, d2))
    }

    private static func between(_ a: Date, _ b: Date) -> DateInterval? {
        let s = Calendar.current.startOfDay(for: a), e = Calendar.current.startOfDay(for: b)
        return e > s ? DateInterval(start: s, end: e) : nil
    }

    private static func days(_ start: Date, _ n: Int) -> DateInterval? {
        between(start, start.addingTimeInterval(Double(n) * 86_400 + 3600))
    }

    /// The nth weekday (1 = Sunday … 7 = Saturday) of a month.
    static func nth(_ n: Int, weekday: Int, month: Int, year: Int) -> Date? {
        Calendar.current.date(from: DateComponents(year: year, month: month, weekday: weekday, weekdayOrdinal: n))
    }

    private static func last(weekday: Int, month: Int, year: Int) -> Date? {
        Calendar.current.date(from: DateComponents(year: year, month: month, weekday: weekday, weekdayOrdinal: -1))
    }

    /// The day after the fourth Thursday of November.
    static func blackFriday(_ y: Int) -> Date? {
        nth(4, weekday: 5, month: 11, year: y).map { $0.addingTimeInterval(86_400) }
    }

    /// Easter Sunday (Western), by the Anonymous Gregorian algorithm.
    static func easter(_ y: Int) -> Date? {
        let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31, day = ((h + l - 7 * m + 114) % 31) + 1
        return date(y, month, day)
    }

    private static func mothersDay(_ r: SaleRegion, _ y: Int) -> Date? {
        switch r {
        case .uk, .ie: return easter(y).map { $0.addingTimeInterval(-21 * 86_400) } // Mothering Sunday
        case .mx: return date(y, 5, 10)
        case .fr:
            // Last Sunday of May (first Sunday of June when that's Pentecost; close enough for a sale window).
            return last(weekday: 1, month: 5, year: y)
        default: return nth(2, weekday: 1, month: 5, year: y)
        }
    }

    private static func fathersDay(_ r: SaleRegion, _ y: Int) -> Date? {
        switch r {
        case .au: return nth(1, weekday: 1, month: 9, year: y)
        case .br: return nth(2, weekday: 1, month: 8, year: y)
        case .de, .it: return nil
        default: return nth(3, weekday: 1, month: 6, year: y)
        }
    }

    /// Diwali moves with the lunar calendar; these are its published dates.
    private static func diwali(_ y: Int) -> Date? {
        let known: [Int: (Int, Int)] = [2025: (10, 20), 2026: (11, 8), 2027: (10, 29), 2028: (10, 17),
                                        2029: (11, 5), 2030: (10, 26), 2031: (11, 14), 2032: (11, 2)]
        return known[y].map { date(y, $0.0, $0.1) }
    }
}
