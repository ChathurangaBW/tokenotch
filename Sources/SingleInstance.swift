import Darwin
import Foundation

/// Keeps one Tokenotch running when several copies exist, such as one from Homebrew and one built here.
/// The newest version wins, so installing an update replaces the old copy instead of quitting itself.
enum SingleInstance {
    /// Another copy that is already running.
    struct Other: Equatable {
        var version: String
        var launched: Date
        /// The app on disk was replaced after this copy started, so the version on disk isn't what it is running.
        var staleOnDisk = false
    }

    enum Decision: Equatable {
        /// Nothing else is running.
        case proceed
        /// Only older copies are running: ask them to quit and take over.
        case replaceOthers
        /// A newer copy, or an equal one that started first, is already running: quit.
        case quit
    }

    /// When a process started, from the system, which works however it was launched (`NSRunningApplication.launchDate` is
    /// missing for apps started from a shell).
    static func started(pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000)
    }

    /// A version and build number joined for comparison, such as "1.4.0.8".
    static func version(_ info: [String: Any]?) -> String {
        "\(info?["CFBundleShortVersionString"] as? String ?? "0").\(info?["CFBundleVersion"] as? String ?? "0")"
    }

    /// When a file was put where it is. A downloaded update keeps the date it was built, which can be before the old copy
    /// started, so this also looks at when the file's record on disk last changed.
    static func installed(_ url: URL) -> Date? {
        var s = stat()
        guard stat(url.path, &s) == 0 else { return nil }
        func date(_ t: timespec) -> Date { Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_nsec) / 1_000_000_000) }
        return max(date(s.st_mtimespec), date(s.st_ctimespec))
    }

    /// True if the app on disk is newer than the moment `launched`, which means a process started from it earlier is out of date.
    static func isStale(executableInstalled: Date?, launched: Date?) -> Bool {
        guard let m = executableInstalled, let l = launched else { return false }
        return m > l.addingTimeInterval(1)
    }

    /// What a starting copy should do. A copy that is out of date on disk never wins; of two identical copies the first one stays,
    /// so two started at once can't both quit.
    static func decide(mine: String, launched: Date, others: [Other]) -> Decision {
        if others.isEmpty { return .proceed }
        let blocked = others.contains { o in
            guard !o.staleOnDisk else { return false }
            switch o.version.compare(mine, options: .numeric) {
            case .orderedDescending: return true
            case .orderedSame: return o.launched < launched
            case .orderedAscending: return false
            }
        }
        return blocked ? .quit : .replaceOthers
    }
}
