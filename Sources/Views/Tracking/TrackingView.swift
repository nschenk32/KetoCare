import CoreData
import SwiftUI

/// All metrics (or one group of them), grouped, with latest values.
struct TrackingView: View {
    @ObservedObject var profile: Profile
    let group: String?
    let title: String

    @FetchRequest private var metrics: FetchedResults<MetricDefinition>
    @FetchRequest private var entries: FetchedResults<LogEntry>  // drives refresh when anything is logged
    @State private var editing: MetricDefinition?
    @State private var creating = false
    @State private var logging: MetricDefinition?
    @State private var panelGroup: String?
    @State private var showArchived = false

    init(profile: Profile, group: String?, title: String) {
        self.profile = profile
        self.group = group
        self.title = title
        var predicate = NSPredicate(format: "profile == %@", profile)
        if let group { predicate = NSPredicate(format: "profile == %@ AND group == %@", profile, group) }
        _metrics = FetchRequest(sortDescriptors: [SortDescriptor(\.group), SortDescriptor(\.sortOrder), SortDescriptor(\.name)], predicate: predicate)
        let since = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
        _entries = FetchRequest(sortDescriptors: [SortDescriptor(\.timestamp, order: .reverse)],
                                predicate: NSPredicate(format: "profile == %@ AND timestamp >= %@", profile, since as NSDate))
    }

    private var grouped: [(String, [MetricDefinition])] {
        let visible = metrics.filter { showArchived || !$0.isArchived }
        var order: [String] = []
        var dict: [String: [MetricDefinition]] = [:]
        for m in visible {
            let g = m.groupName
            if dict[g] == nil { order.append(g) }
            dict[g, default: []].append(m)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        List {
            if metrics.isEmpty {
                ContentUnavailableView("Nothing to track yet", systemImage: "chart.xyaxis.line",
                                       description: Text("Add a metric with the + button, or apply a template in Settings."))
            }
            ForEach(grouped, id: \.0) { name, list in
                Section {
                    ForEach(list, id: \.objectID) { m in
                        NavigationLink { MetricDetailView(metric: m) } label: { MetricRow(metric: m) }
                            .swipeActions(edge: .leading) {
                                if !m.isFormula { Button("Log") { logging = m }.tint(.accentColor) }
                            }
                            .swipeActions {
                                Button("Edit") { editing = m }.tint(.gray)
                            }
                    }
                } header: {
                    HStack {
                        Text(name)
                        Spacer()
                        if list.filter({ !$0.isFormula && $0.kind.isNumeric }).count > 1 {
                            Button("Log together") { panelGroup = name }.font(.caption.weight(.semibold)).textCase(nil)
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { creating = true } label: { Label("New metric", systemImage: "plus") }
                    Toggle("Show archived", isOn: $showArchived)
                    ReportButton(label: "History PDF", fileName: "\(title) – \(profile.displayName)") {
                        ReportBuilder.metricHistory(profile: profile, metrics: metrics.filter { !$0.isArchived && $0.kind.isNumeric },
                                                    from: ChartRange.month.from, to: Date(), title: "\(title) history",
                                                    sessions: profile.allSessions)
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(object: $editing) { m in MetricEditor(profile: profile, metric: m) }
        .sheet(isPresented: $creating) { MetricEditor(profile: profile, metric: nil, presetGroup: group) }
        .sheet(object: $logging) { m in LogEntrySheet(metric: m) }
        .sheet(item: Binding(get: { panelGroup.map(GroupID.init) }, set: { panelGroup = $0?.name })) { g in
            PanelLogSheet(metrics: metrics.filter { $0.groupName == g.name && !$0.isArchived && !$0.isFormula && $0.kind.isNumeric },
                          title: g.name)
        }
    }

    private struct GroupID: Identifiable { let name: String; var id: String { name } }
}

struct MetricRow: View {
    @ObservedObject var metric: MetricDefinition

    var body: some View {
        HStack(spacing: 12) {
            SymbolImage(name: metric.iconName, fallback: "circle.dashed")
                .foregroundStyle(HexColor.color(metric.colorHex) ?? .accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.displayName).font(.body.weight(.medium))
                if let last = metric.latestEntry?.timestamp {
                    Text(last.relativeShort).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if metric.aggregation == .sum || metric.aggregation == .count {
                    Text(metric.format(metric.aggregate(on: Date()))).font(.body.monospacedDigit().weight(.semibold))
                    Text("today").font(.caption2).foregroundStyle(.secondary)
                } else if let e = metric.latestEntry {
                    Text(metric.format(e)).font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(metric.isOutOfAlertRange(e.value?.doubleValue) ? Color.red : Color.primary)
                }
            }
            if metric.isArchived { Image(systemName: "archivebox").foregroundStyle(.secondary) }
        }
    }
}
