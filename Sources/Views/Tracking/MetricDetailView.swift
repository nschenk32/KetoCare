import CoreData
import SwiftUI

struct MetricDetailView: View {
    @ObservedObject var metric: MetricDefinition
    @Environment(\.managedObjectContext) private var ctx
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @State private var range: ChartRange = .twoWeeks
    @State private var logging = false
    @State private var editing = false
    @State private var editingEntry: LogEntry?

    init(metric: MetricDefinition) {
        self.metric = metric
        _entries = FetchRequest(sortDescriptors: [SortDescriptor(\.timestamp, order: .reverse)],
                                predicate: NSPredicate(format: "metric == %@", metric))
    }

    private var inRange: [LogEntry] {
        let from = range.from
        return Array(entries.filter { ($0.timestamp ?? .distantPast) >= from }.reversed())
    }

    var body: some View {
        List {
            if metric.kind.isNumeric && metric.chartStyle != .none {
                Section {
                    Picker("Range", selection: $range) {
                        ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    MetricChart(metric: metric, entries: inRange, from: range.from, to: Date(),
                                sessions: metric.profile?.allSessions ?? [])
                        .frame(height: 220)
                    stats
                }
            }
            if metric.chartStyle == .dailyBars || metric.dailyGoal != nil {
                Section("Today") {
                    let today = metric.aggregate(on: Date())
                    HStack {
                        Text(metric.format(today)).font(.title2.weight(.semibold))
                        if let goal = metric.dailyGoal?.doubleValue {
                            Text("of \(metric.format(goal))").foregroundStyle(.secondary)
                        }
                    }
                    if let goal = metric.dailyGoal?.doubleValue, goal > 0 {
                        ProgressView(value: min(1, (today ?? 0) / goal))
                    }
                }
            }
            Section("History") {
                if entries.isEmpty { Text("No entries yet").foregroundStyle(.secondary) }
                ForEach(entries.prefix(500), id: \.objectID) { e in
                    Button { editingEntry = e } label: { EntryRow(entry: e, metric: metric) }
                        .buttonStyle(.plain)
                }
                .onDelete { idx in
                    let list = Array(entries.prefix(500))
                    idx.map { list[$0] }.forEach(ctx.delete)
                    PersistenceController.shared.save(ctx)
                }
            }
        }
        .navigationTitle(metric.displayName)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button { editing = true } label: { Label("Edit metric", systemImage: "slider.horizontal.3") }
                    if let profile = metric.profile {
                        ReportButton(label: "History PDF", fileName: "\(metric.displayName) – \(profile.displayName)") {
                            ReportBuilder.metricHistory(profile: profile, metrics: [metric], from: range.from, to: Date(),
                                                        title: "\(metric.displayName) history", sessions: profile.allSessions)
                        }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                if !metric.isFormula {
                    Button { logging = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Log \(metric.displayName)")
                }
            }
        }
        .sheet(isPresented: $logging) { LogEntrySheet(metric: metric) }
        .sheet(isPresented: $editing) { if let p = metric.profile { MetricEditor(profile: p, metric: metric) } }
        .sheet(object: $editingEntry) { e in LogEntrySheet(metric: metric, existing: e) }
    }

    @ViewBuilder private var stats: some View {
        let values = inRange.compactMap { $0.value?.doubleValue }
        if !values.isEmpty {
            HStack {
                stat("Avg", Aggregation.average.apply(values))
                stat("Low", values.min())
                stat("High", values.max())
                stat("Entries", Double(values.count), plain: true)
            }
        }
    }

    private func stat(_ label: String, _ v: Double?, plain: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(plain ? ValueFormat.string(v, decimals: 0) : metric.format(v, withUnit: false)).font(.headline.monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct EntryRow: View {
    @ObservedObject var entry: LogEntry
    let metric: MetricDefinition

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.timestamp?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                let sub = [entry.note, entry.loggedBy.map { "by \($0)" }, entry.isDerived ? "calculated" : nil]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(metric.format(entry)).font(.body.monospacedDigit().weight(.semibold))
                .foregroundStyle(metric.isOutOfAlertRange(entry.value?.doubleValue) ? Color.red : Color.primary)
        }
        .contentShape(Rectangle())
    }
}
