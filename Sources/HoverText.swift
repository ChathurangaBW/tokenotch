import Foundation

/// The words shown when the pointer rests on something in the dropdown or the sessions panel.
///
/// None of them counts seconds: changing a tooltip's text while the pointer rests there starts its delay again, so times are
/// written as clock times.
enum HoverText {
    /// "today at 4:00 PM", "tomorrow at …", "Fri at …" for a few days either way, and the date further off, where a weekday alone
    /// could be mistaken for this week's.
    static func when(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let day = switch days {
        case 0: "today"
        case 1: "tomorrow"
        case -1: "yesterday"
        case -5...5: date.formatted(.dateTime.weekday(.abbreviated))
        default: date.formatted(.dateTime.month(.abbreviated).day())
        }
        return day + " at " + date.formatted(date: .omitted, time: .shortened)
    }

    /// A usage limit: what is used and left, when it resets, whether use is ahead of the clock, and when the bar changes colour.
    static func limit(_ name: String, percent: Double?, resetsAt: Date?, elapsed: Double?, warning: Double, critical: Double,
                      now: Date = Date()) -> String {
        var lines = [name]
        guard let p = percent else { return name + "\nWaiting for Claude's numbers" }
        lines.append("\(Int(p.rounded()))% used · \(max(0, 100 - Int(p.rounded())))% left")
        if let r = resetsAt, r > now { lines.append("Resets " + when(r, now: now)) }
        if let elapsed {
            lines.append("The white mark shows how much of the period has passed")
            lines.append(p > elapsed * 100 ? "The bar is past the mark: more used than time gone" : "The bar is within the mark")
        }
        lines.append("Orange from \(Int(warning))%, red from \(Int(critical))%")
        return lines.joined(separator: "\n")
    }

    /// One row of the sessions panel: everything known about the session, and what a click does.
    static func session(_ s: SessionInfo, model: String?, context: Double?, now: Date = Date()) -> String {
        var lines = [SessionRules.name(s)]
        if let f = s.folder { lines.append(f) }
        let state = s.working ? "Working" : "Idle"
        lines.append(s.since.map { "\(state) since " + when($0, now: now) } ?? state)
        if s.started > 0 { lines.append("Opened " + when(Date(timeIntervalSince1970: Double(s.started) / 1_000_000), now: now)) }
        if let model { lines.append("Model: \(model)") }
        if let context {
            let used = Int(context.rounded())
            lines.append("Context: \(used)% used · \(max(0, 100 - used))% left")
            if SessionRules.nearlyFull(context) { lines.append("Getting full: /compact it, or start a new session") }
        }
        if s.folder != nil { lines.append("Click to show the folder in Finder") }
        return lines.joined(separator: "\n")
    }
}
