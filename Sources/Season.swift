import Foundation

/// How the app looks. The raw values are what the Theme setting stores; "auto", or nothing yet, follows the calendar.
enum Theme: String, CaseIterable {
    case standard = "default", christmas, newYear = "newyear", valentine, easter, halloween
    static let automatic = "auto"

    var name: String {
        switch self {
        case .standard: "Standard"
        case .christmas: "Christmas"
        case .newYear: "New Year"
        case .valentine: "Valentine"
        case .easter: "Easter"
        case .halloween: "Halloween"
        }
    }

    static func current(_ setting: String?, on date: Date = Date(), in zone: TimeZone = .current) -> Theme {
        setting.flatMap(Theme.init) ?? season(on: date, in: zone)
    }

    /// The theme for a day, by the local date. Always counted in the Gregorian calendar, whichever one the Mac shows.
    static func season(on date: Date, in zone: TimeZone = .current) -> Theme {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = d.year, let month = d.month, let day = d.day else { return .standard }
        switch (month, day) {
        case (12, 1...26): return .christmas
        case (12, 30...), (1, 1...2): return .newYear
        case (2, 10...14): return .valentine
        case (10, 24...31): return .halloween
        case (3...4, _): // from the Monday before Easter Sunday to Easter Monday, counted in days since 1 March
            let easter = easterSunday(year), today = (month - 3) * 31 + day
            return (easter - 6...easter + 1).contains(today) ? .easter : .standard
        default: return .standard
        }
    }

    /// Western Easter Sunday as a day of March, so 32 is 1 April (the "anonymous Gregorian" method).
    static func easterSunday(_ y: Int) -> Int {
        let a = y % 19, b = y / 100, c = y % 100
        let h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
        let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
        return h + l - 7 * ((a + 11 * h + 22 * l) / 451) + 22
    }
}
