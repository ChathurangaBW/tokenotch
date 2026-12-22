import Foundation

func singleInstanceTests() {
    func expect(_ n: String, _ ok: Bool) { check(n, ok ? 1 : 0, 1) }
    let t0 = Date(timeIntervalSince1970: 1_000_000), t1 = t0.addingTimeInterval(60)
    func other(_ v: String, _ at: Date, stale: Bool = false) -> SingleInstance.Other { .init(version: v, launched: at, staleOnDisk: stale) }
    expect("alone, it starts", SingleInstance.decide(mine: "1.4.0.8", launched: t1, others: []) == .proceed)
    expect("a newer copy replaces an older one", SingleInstance.decide(mine: "1.4.0.8", launched: t1, others: [other("1.3.1.7", t0)]) == .replaceOthers)
    expect("a newer build of the same version replaces it", SingleInstance.decide(mine: "1.4.0.9", launched: t1, others: [other("1.4.0.8", t0)]) == .replaceOthers)
    expect("an older copy leaves a newer one alone", SingleInstance.decide(mine: "1.3.1.7", launched: t1, others: [other("1.4.0.8", t0)]) == .quit)
    expect("an identical copy that started later quits", SingleInstance.decide(mine: "1.4.0.8", launched: t1, others: [other("1.4.0.8", t0)]) == .quit)
    expect("of two identical copies started at once, only the later one quits", SingleInstance.decide(mine: "1.4.0.8", launched: t0, others: [other("1.4.0.8", t1)]) == .replaceOthers)
    expect("any newer copy running means quit", SingleInstance.decide(mine: "1.4.0.8", launched: t1, others: [other("1.3.0.1", t0), other("1.5.0.1", t0)]) == .quit)
    expect("versions compare as numbers", SingleInstance.decide(mine: "1.10.0.1", launched: t1, others: [other("1.9.0.9", t0)]) == .replaceOthers)
    expect("a copy with no version counts as oldest", SingleInstance.decide(mine: "1.0.0.1", launched: t1, others: [other(SingleInstance.version(nil), t0)]) == .replaceOthers)
    // Updating in place: the old process still runs, but its app on disk now says the new version.
    expect("a copy replaced on disk while running is replaced", SingleInstance.decide(mine: "1.4.0.8", launched: t1, others: [other("1.4.0.8", t0, stale: true)]) == .replaceOthers)
    expect("staleness is when the app on disk is newer than the process", SingleInstance.isStale(executableModified: t1, launched: t0)
           && !SingleInstance.isStale(executableModified: t0, launched: t1) && !SingleInstance.isStale(executableModified: nil, launched: t0))
    expect("version text", SingleInstance.version(["CFBundleShortVersionString": "1.4.0", "CFBundleVersion": "8"]) == "1.4.0.8")
}
