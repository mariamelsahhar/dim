import SwiftUI
import Charts

struct StatsView: View {
    @ObservedObject private var history = History.shared
    @ObservedObject private var engine = TimerEngine.shared
    @State private var range = 7

    // Renaming
    @State private var renamingSession: FocusSession?
    @State private var renamingGroup: String?
    @State private var newName = ""
    @State private var addingSession = false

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
            let live = cal.isDateInToday(d) ? engine.currentFocusSecondsToday : 0   // session in progress
            return DayTotal(day: d, minutes: (history.seconds(on: d) + live) / 60)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    Text("your focus").font(Theme.font(24, .semibold))
                    Spacer()
                    Button { addingSession = true } label: { Label("add session", systemImage: "plus") }
                        .appleButton()
                        .help("log a focus session you did earlier")
                    ChipPicker(selection: $range, options: [(7, "week"), (30, "month"), (365, "year")])
                }

                HStack(spacing: 12) {
                    tile(formatDuration(engine.todayFocusSeconds), "today")
                    tile(formatDuration(history.seconds(inLast: range) + engine.currentFocusSeconds), range == 7 ? "this week" : range == 30 ? "this month" : "this year")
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
                            .contentShape(Rectangle())
                            .contextMenu {
                                Button("rename all \"\(item.0)\" sessions…") {
                                    newName = item.0 == "untitled" ? "" : item.0
                                    renamingGroup = item.0
                                }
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
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { newName = s.name; renamingSession = s }
                        .contextMenu {
                            Button("rename…") { newName = s.name; renamingSession = s }
                            if let prev = history.sessionBefore(s) {
                                Button("merge with the session before (\(prev.name.isEmpty ? "untitled" : prev.name.lowercased()), \(formatDuration(prev.seconds)))") {
                                    history.mergeWithPrevious(s)
                                }
                            }
                            Divider()
                            Button("delete", role: .destructive) { history.delete(s) }
                        }
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 44).padding(.bottom, 32)
        }
        .alert("rename session", isPresented: Binding(get: { renamingSession != nil },
                                                      set: { if !$0 { renamingSession = nil } })) {
            TextField("name", text: $newName)
            Button("save") { if let s = renamingSession { history.rename(s, to: newName) }; renamingSession = nil }
            Button("cancel", role: .cancel) { renamingSession = nil }
        }
        .alert("rename all \"\(renamingGroup ?? "")\" sessions", isPresented: Binding(get: { renamingGroup != nil },
                                                      set: { if !$0 { renamingGroup = nil } })) {
            TextField("new name", text: $newName)
            Button("rename all") { if let g = renamingGroup { history.renameAll(from: g, to: newName) }; renamingGroup = nil }
            Button("cancel", role: .cancel) { renamingGroup = nil }
        } message: {
            Text("every session with this name will be renamed. use an existing name to merge them.")
        }
        .sheet(isPresented: $addingSession) { AddSessionSheet() }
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
        .glassCard(12)
    }
}

/// Log a focus session you did earlier (e.g. before you had dim open).
struct AddSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = TimerEngine.shared.sessionName
    @State private var minutes = 90
    @State private var endedAt = Date()
    @State private var finished = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("add a past session").font(Theme.font(18, .semibold))

            Form {
                TextField("name", text: $name, prompt: Text("what were you working on?"))
                HStack {
                    Text("length")
                    Spacer()
                    TextField("", value: $minutes, format: .number)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 60)
                    Text("min").foregroundStyle(.secondary)
                    Stepper("", value: $minutes, in: 1...600, step: 5).labelsHidden()
                }
                DatePicker("ended at", selection: $endedAt, in: ...Date(),
                           displayedComponents: [.date, .hourAndMinute])
                Toggle("finished the whole session", isOn: $finished)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            HStack {
                Spacer()
                Button("cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .appleButton()
                Button("add") {
                    let secs = Double(max(1, minutes)) * 60
                    History.shared.add(FocusSession(name: name.trimmingCharacters(in: .whitespaces),
                                                    start: endedAt.addingTimeInterval(-secs),
                                                    end: endedAt, seconds: secs, completed: finished))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Theme.focus)
                .foregroundStyle(.black)
            }
        }
        .padding(24)
        .frame(width: 420)
        .environment(\.colorScheme, .dark)
    }
}
