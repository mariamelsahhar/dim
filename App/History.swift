import Foundation
import AppKit
import UniformTypeIdentifiers

/// One finished (or partly finished) focus session.
struct FocusSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var start: Date
    var end: Date
    var seconds: Double
    /// false = stopped early (skipped, restarted or app quit). Missing in older files = finished.
    var completed: Bool? = nil

    var isComplete: Bool { completed ?? true }
}

/// Saves focus sessions to ~/Library/Application Support/dim/history.json.
final class History: ObservableObject {
    static let shared = History()

    @Published private(set) var sessions: [FocusSession] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dim", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }()

    init() { load() }

    /// The session that ended just before this one (nil if it's the oldest).
    func sessionBefore(_ s: FocusSession) -> FocusSession? {
        sessions.filter { $0.id != s.id && $0.end <= s.end }.max(by: { $0.end < $1.end })
    }

    /// Merge a session into the one before it: one session covering both, with both times added.
    /// Keeps the later session's name (or the earlier one's, if the later one has no name).
    func mergeWithPrevious(_ s: FocusSession) {
        guard let prev = sessionBefore(s),
              let i = sessions.firstIndex(where: { $0.id == prev.id }),
              let j = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        var merged = sessions[i]
        let laterName = sessions[j].name.trimmingCharacters(in: .whitespaces)
        if !laterName.isEmpty { merged.name = laterName }
        merged.start = min(sessions[i].start, sessions[j].start)
        merged.end = max(sessions[i].end, sessions[j].end)
        merged.seconds = sessions[i].seconds + sessions[j].seconds
        merged.completed = (sessions[i].isComplete || sessions[j].isComplete)
        sessions[i] = merged
        sessions.remove(at: j)
        save()
    }

    func add(_ s: FocusSession) {
        sessions.append(s)
        save()
    }

    /// Rename one session.
    func rename(_ s: FocusSession, to name: String) {
        guard let i = sessions.firstIndex(where: { $0.id == s.id }) else { return }
        sessions[i].name = name.trimmingCharacters(in: .whitespaces)
        save()
    }

    /// Rename every session with this name (as shown in stats: lowercased, "untitled" = no name).
    func renameAll(from shown: String, to name: String) {
        let new = name.trimmingCharacters(in: .whitespaces)
        for i in sessions.indices {
            let current = sessions[i].name.trimmingCharacters(in: .whitespaces)
            let key = current.isEmpty ? "untitled" : current.lowercased()
            if key == shown { sessions[i].name = new }
        }
        save()
    }

    func delete(_ s: FocusSession) {
        sessions.removeAll { $0.id == s.id }
        save()
    }

    func clear() {
        sessions = []
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        sessions = (try? dec.decode([FocusSession].self, from: data)) ?? []
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(sessions) { try? data.write(to: fileURL, options: .atomic) }
    }

    // MARK: Stats

    func sessions(on day: Date) -> [FocusSession] {
        let cal = Calendar.current
        return sessions.filter { cal.isDate($0.end, inSameDayAs: day) }
    }

    /// The part of a session's focus time that falls between `from` and `to`.
    /// A session that crosses midnight is split by time; pauses are spread evenly.
    static func seconds(of s: FocusSession, from: Date, to: Date) -> Double {
        let span = s.end.timeIntervalSince(s.start)
        guard span > 0 else { return (s.end >= from && s.end < to) ? s.seconds : 0 }
        let overlap = max(0, min(s.end, to).timeIntervalSince(max(s.start, from)))
        return s.seconds * min(1, overlap / span)
    }

    /// Focus time on a day. Sessions that cross midnight count partly on each day.
    func seconds(on day: Date) -> Double {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        return sessions.reduce(0) { $0 + Self.seconds(of: $1, from: start, to: end) }
    }

    /// Finished (not cut short) focus sessions on a day.
    func completedCount(on day: Date) -> Int { sessions(on: day).filter { $0.isComplete }.count }

    func seconds(inLast days: Int) -> Double {
        let cutoff = Calendar.current.date(byAdding: .day, value: -(days - 1),
                                           to: Calendar.current.startOfDay(for: Date()))!
        return sessions.reduce(0) { $0 + Self.seconds(of: $1, from: cutoff, to: .distantFuture) }
    }

    func count(inLast days: Int) -> Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -(days - 1),
                                           to: Calendar.current.startOfDay(for: Date()))!
        return sessions.filter { $0.end >= cutoff }.count
    }

    /// Days in a row (ending today or yesterday) with at least one focus session.
    var streak: Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: Date())
        if sessions(on: day).isEmpty { day = cal.date(byAdding: .day, value: -1, to: day)! }
        var n = 0
        while !sessions(on: day).isEmpty {
            n += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }

    /// Total focus time per session name over the last `days` days, biggest first.
    func byName(inLast days: Int) -> [(String, Double)] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -(days - 1),
                                           to: Calendar.current.startOfDay(for: Date()))!
        var totals: [String: Double] = [:]
        for s in sessions where s.end >= cutoff {
            let key = s.name.trimmingCharacters(in: .whitespaces).isEmpty ? "untitled" : s.name.lowercased()
            totals[key, default: 0] += Self.seconds(of: s, from: cutoff, to: .distantFuture)
        }
        return totals.sorted { $0.value > $1.value }
    }

    // MARK: Export

    func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "focus-sessions.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let f = ISO8601DateFormatter()
        var lines = ["name,start,end,minutes"]
        for s in sessions {
            let name = "\"" + s.name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            lines.append("\(name),\(f.string(from: s.start)),\(f.string(from: s.end)),\(Int((s.seconds / 60).rounded()))")
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

func formatDuration(_ seconds: Double) -> String {
    if seconds > 0 && seconds < 60 { return "\(Int(seconds.rounded()))s" }
    let m = Int((seconds / 60).rounded())
    if m < 60 { return "\(m)m" }
    return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
}

func formatClock(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.rounded(.up)))
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}
