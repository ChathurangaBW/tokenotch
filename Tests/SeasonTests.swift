import Foundation

func seasonTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    let utc = TimeZone(identifier: "UTC")!
    func on(_ day: String, _ time: String = "12:00:00", _ zone: TimeZone? = nil) -> Theme { Theme.season(on: parseDate("\(day)T\(time)Z")!, in: zone ?? utc) }
    func edges(_ t: Theme, _ before: String, _ first: String, _ last: String, _ after: String) {
        expect("\(t.name): \(first) to \(last)", on(before) != t && on(first, "00:00:00") == t && on(last, "23:59:59") == t && on(after, "00:00:00") != t)
    }
    edges(.christmas, "2026-11-30", "2026-12-01", "2026-12-26", "2026-12-27")
    edges(.newYear, "2026-12-29", "2026-12-30", "2027-01-02", "2027-01-03")
    edges(.valentine, "2027-02-09", "2027-02-10", "2027-02-14", "2027-02-15")
    edges(.halloween, "2027-10-23", "2027-10-24", "2027-10-31", "2027-11-01")
    edges(.easter, "2027-03-21", "2027-03-22", "2027-03-29", "2027-03-30") // Easter Sunday 28 March 2027
    edges(.easter, "2028-04-09", "2028-04-10", "2028-04-17", "2028-04-18") // 16 April 2028
    edges(.easter, "2029-03-25", "2029-03-26", "2029-04-02", "2029-04-03") // 1 April 2029, across two months
    // Published dates, as days of March, including the earliest (22 March) and latest (25 April) possible.
    let known = [1818: 22, 2008: 23, 2024: 31, 2025: 51, 2026: 36, 2027: 28, 2028: 47, 2029: 32, 2030: 52, 2038: 56, 2049: 49, 2076: 50]
    expect("Easter Sunday in 12 known years", known.allSatisfy { Theme.easterSunday($0.key) == $0.value })
    expect("an ordinary day is Standard", on("2027-07-01") == .standard && on("2026-12-28") == .standard)
    expect("the local date counts", on("2026-11-30", "20:00:00", TimeZone(identifier: "Asia/Colombo")!) == .christmas && on("2026-12-01", "03:00:00", TimeZone(identifier: "America/New_York")!) == .standard)

    let july = parseDate("2027-07-01T12:00:00Z")!, xmas = parseDate("2026-12-25T12:00:00Z")!
    expect("never chosen, or Automatic: the calendar", [nil, "auto"].allSatisfy { Theme.current($0, on: xmas, in: utc) == .christmas && Theme.current($0, on: july, in: utc) == .standard })
    expect("a chosen theme stays all year", Theme.allCases.allSatisfy { t in [xmas, july].allSatisfy { Theme.current(t.rawValue, on: $0, in: utc) == t } })
    expect("earlier settings still work", Theme.current("default", on: xmas, in: utc) == .standard && Theme.current("christmas", on: july, in: utc) == .christmas)
    expect("an unknown setting follows the calendar", Theme.current("spring", on: july, in: utc) == .standard)
}
