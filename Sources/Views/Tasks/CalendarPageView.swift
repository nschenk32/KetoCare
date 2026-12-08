import CoreData
import SwiftUI

/// Month calendar showing tasks, refills, mode periods, calendar events, and how much was logged each day.
struct CalendarPageView: View {
    @ObservedObject var profile: Profile
    let title: String
    @FetchRequest private var tasks: FetchedResults<CareTask>
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @State private var month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var selected = Calendar.current.startOfDay(for: Date())
    @State private var creating = false
    @State private var editing: CareTask?

    private let cal = Calendar.current

    init(profile: Profile, title: String) {
        self.profile = profile
        self.title = title
        _tasks = FetchRequest(sortDescriptors: [SortDescriptor(\.dueDate)], predicate: NSPredicate(format: "profile == %@", profile))
        let since = Calendar.current.date(byAdding: .month, value: -3, to: Date()) ?? Date()
        _entries = FetchRequest(sortDescriptors: [SortDescriptor(\.timestamp)],
                                predicate: NSPredicate(format: "profile == %@ AND timestamp >= %@", profile, since as NSDate))
    }

    private var days: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let firstWeekday = cal.component(.weekday, from: month)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private var monthEnd: Date { cal.date(byAdding: .month, value: 1, to: month) ?? month }

    private var itemsByDay: [Date: [UpcomingItem]] {
        var out: [Date: [UpcomingItem]] = [:]
        for t in tasks {
            let occs: [Date]
            if t.recurrence.isRepeating, let d = t.dueDate {
                occs = t.recurrence.occurrences(start: d, from: month, to: monthEnd)
            } else {
                occs = t.dueDate.map { [$0] }.map { $0.filter { $0 >= month && $0 < monthEnd } } ?? []
            }
            for o in occs {
                out[cal.startOfDay(for: o), default: []].append(UpcomingItem(
                    id: "\(t.objectID.uriRepresentation())\(o.timeIntervalSince1970)", date: o, title: t.displayTitle,
                    subtitle: t.isAllDay ? "All day" : o.formatted(date: .omitted, time: .shortened),
                    tag: t.category ?? "Task", colorHex: t.metric?.colorHex, kind: .task(t, o)))
            }
        }
        for e in CalendarSync.shared.externalEvents(from: month, to: monthEnd) {
            out[cal.startOfDay(for: e.start), default: []].append(UpcomingItem(
                id: "e\(e.id)", date: e.start, title: e.title,
                subtitle: (e.isAllDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened)) + " · \(e.calendarTitle)",
                tag: "Calendar", colorHex: e.colorHex, kind: .external(e)))
        }
        return out
    }

    private var entryCounts: [Date: Int] {
        var out: [Date: Int] = [:]
        for e in entries { if let t = e.timestamp { out[cal.startOfDay(for: t), default: 0] += 1 } }
        return out
    }

    private func modeColor(on day: Date) -> Color? {
        let end = cal.date(byAdding: .day, value: 1, to: day) ?? day
        for s in profile.allSessions {
            if (s.startedAt ?? .distantFuture) < end && (s.endedAt ?? .distantFuture) >= day {
                return HexColor.color(s.mode?.colorHex) ?? .orange
            }
        }
        return nil
    }

    var body: some View {
        let byDay = itemsByDay
        let counts = entryCounts
        List {
            Section {
                HStack {
                    Button { month = cal.date(byAdding: .month, value: -1, to: month) ?? month } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous month")
                    Spacer()
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                    Spacer()
                    Button { month = cal.date(byAdding: .month, value: 1, to: month) ?? month } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Next month")
                }
                .buttonStyle(.borderless)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, d in Text(d).font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
                    ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                        if let day {
                            dayCell(day, items: byDay[day] ?? [], count: counts[day] ?? 0)
                        } else {
                            Color.clear.frame(height: 44)
                        }
                    }
                }
            }
            Section(selected.formatted(date: .complete, time: .omitted)) {
                let list = (byDay[selected] ?? []).sorted { $0.date < $1.date }
                if list.isEmpty { Text("Nothing scheduled").foregroundStyle(.secondary) }
                ForEach(list) { item in
                    UpcomingRow(item: item, profile: profile)
                        .contentShape(Rectangle())
                        .onTapGesture { if case .task(let t, _) = item.kind { editing = t } }
                }
                let n = counts[selected] ?? 0
                if n > 0 { Text("\(n) entries logged").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { creating = true } label: { Image(systemName: "plus") } }
        }
        .sheet(isPresented: $creating) {
            TaskEditor(profile: profile, task: nil, presetDate: cal.date(bySettingHour: 9, minute: 0, second: 0, of: selected))
        }
        .sheet(object: $editing) { t in TaskEditor(profile: profile, task: t) }
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortWeekdaySymbols
        let shift = cal.firstWeekday - 1
        return Array(s[shift...] + s[..<shift])
    }

    private func dayCell(_ day: Date, items: [UpcomingItem], count: Int) -> some View {
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let isToday = cal.isDateInToday(day)
        return Button { selected = day } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: day))")
                    .font(.callout.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Color.accentColor : Color.primary))
                HStack(spacing: 2) {
                    ForEach(items.prefix(3)) { i in Circle().fill(HexColor.color(i.colorHex) ?? .accentColor).frame(width: 5, height: 5) }
                    if count > 0 && items.isEmpty { Circle().fill(Color.secondary.opacity(0.5)).frame(width: 4, height: 4) }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentColor : (modeColor(on: day)?.opacity(0.15) ?? .clear))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(date: .long, time: .omitted)), \(items.count) items")
    }
}

/// Everything logged recently, by anyone sharing the profile.
struct ActivityView: View {
    @ObservedObject var profile: Profile
    let title: String
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @State private var editing: LogEntry?

    init(profile: Profile, title: String) {
        self.profile = profile
        self.title = title
        let req = NSFetchRequest<LogEntry>(entityName: "LogEntry")
        req.predicate = NSPredicate(format: "profile == %@", profile)
        req.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
        req.fetchLimit = 300
        _entries = FetchRequest(fetchRequest: req)
    }

    var body: some View {
        let grouped = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.timestamp ?? .distantPast) }
        List {
            ForEach(grouped.keys.sorted(by: >), id: \.self) { day in
                Section(day.formatted(date: .complete, time: .omitted)) {
                    ForEach(grouped[day] ?? [], id: \.objectID) { e in
                        Button { editing = e } label: {
                            HStack {
                                ColorDot(hex: e.metric?.colorHex, size: 8)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(e.metric?.displayName ?? "–").foregroundStyle(.primary)
                                    Text([e.timestamp?.formatted(date: .omitted, time: .shortened), e.loggedBy.map { "by \($0)" }, e.note]
                                            .compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let m = e.metric { Text(m.format(e)).monospacedDigit().foregroundStyle(.primary) }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .overlay { if entries.isEmpty { ContentUnavailableView("Nothing logged yet", systemImage: "clock") } }
        .sheet(object: $editing) { e in if let m = e.metric { LogEntrySheet(metric: m, existing: e) } }
    }
}
