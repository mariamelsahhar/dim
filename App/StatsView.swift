import SwiftUI
import Charts

struct StatsView: View {
    @ObservedObject private var history = History.shared
    @ObservedObject private var engine = TimerEngine.shared
    @State private var range = 7

    private struct DayTotal: Identifiable {
        let day: Date
        let minutes: Double
        var id: Date { day }
    }

    private var days: [DayTotal] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<range).reversed().map { i in
            let d = cal.date(byAdding: .day, value: -i, to: today)!
            return DayTotal(day: d, minutes: history.seconds(on: d) / 60)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Text("your focus").font(Theme.font(24, .semibold))
                    Spacer()
                    Picker("", selection: $range) {
                        Text("week").tag(7)
                        Text("month").tag(30)
                        Text("year").tag(365)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }

                HStack(spacing: 12) {
                    tile(formatDuration(engine.todayFocusSeconds), "today")
                    tile(formatDuration(history.seconds(inLast: range)), range == 7 ? "this week" : range == 30 ? "this month" : "this year")
                    tile("\(history.count(inLast: range))", "sessions")
                    tile("\(history.streak)", "day streak")
                }

                Chart(days) { d in
                    BarMark(x: .value("day", d.day, unit: .day),
                            y: .value("minutes", d.minutes))
                        .foregroundStyle(Theme.focus)
                        .cornerRadius(3)
                }
                .chartYAxisLabel("minutes")
                .frame(height: 180)

                let names = history.byName(inLast: range)
                if !names.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("by session name").font(Theme.font(14, .semibold)).foregroundStyle(.secondary)
                        ForEach(Array(names.prefix(8)), id: \.0) { item in
                            HStack {
                                Text(item.0).font(Theme.font(14, .medium))
                                Spacer()
                                Text(formatDuration(item.1)).font(Theme.font(14)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("recent sessions").font(Theme.font(14, .semibold)).foregroundStyle(.secondary)
                    if history.sessions.isEmpty {
                        Text("nothing yet. finish a focus session and it'll show up here.")
                            .font(Theme.font(13)).foregroundStyle(.secondary)
                    }
                    ForEach(Array(history.sessions.reversed().prefix(30))) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name.isEmpty ? "untitled" : s.name.lowercased())
                                    .font(Theme.font(14, .medium))
                                Text(s.end.formatted(date: .abbreviated, time: .shortened) + (s.isComplete ? "" : " · unfinished"))
                                    .font(Theme.font(12)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(formatDuration(s.seconds)).font(Theme.font(14, .semibold))
                                .foregroundStyle(Theme.focus)
                        }
                        .padding(.vertical, 4)
                        .contextMenu {
                            Button("delete", role: .destructive) { history.delete(s) }
                        }
                    }
                }
            }
            .padding(24)
        }
        .frame(minWidth: 480, minHeight: 500)
        .background(AppBackground())
        .environment(\.colorScheme, .dark)
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(Theme.font(22, .semibold))
            Text(label).font(Theme.font(12, .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.06)))
    }
}
