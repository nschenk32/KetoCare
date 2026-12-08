import CoreData
import SwiftUI

/// Growth measurements (any metrics in the chosen group, "Growth" by default) over the whole history,
/// with age at each measurement when a date of birth is set. No reference percentiles are built in:
/// which growth chart applies is a clinical choice.
struct GrowthView: View {
    @ObservedObject var profile: Profile
    let group: String
    let title: String
    @FetchRequest private var metrics: FetchedResults<MetricDefinition>
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @State private var logging: MetricDefinition?
    @State private var panel = false

    init(profile: Profile, group: String, title: String) {
        self.profile = profile
        self.group = group
        self.title = title
        _metrics = FetchRequest(sortDescriptors: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)],
                                predicate: NSPredicate(format: "profile == %@ AND group == %@ AND isArchived == NO", profile, group))
        _entries = FetchRequest(sortDescriptors: [SortDescriptor(\.timestamp)],
                                predicate: NSPredicate(format: "metric.profile == %@ AND metric.group == %@", profile, group))
    }

    private var numeric: [MetricDefinition] { metrics.filter { $0.kind.isNumeric } }

    var body: some View {
        List {
            if numeric.isEmpty {
                ContentUnavailableView("No growth metrics", systemImage: "ruler",
                                       description: Text("Add metrics to the \"\(group)\" group (e.g. weight, height)."))
            }
            ForEach(numeric, id: \.objectID) { m in
                Section {
                    let list = m.sortedEntries
                    if let first = list.first?.timestamp {
                        MetricChart(metric: m, entries: list, from: first.addingTimeInterval(-86_400 * 7), to: Date(), sessions: [])
                            .frame(height: 180)
                    }
                    if let last = list.last {
                        HStack {
                            Text("Latest").foregroundStyle(.secondary)
                            Spacer()
                            Text(m.format(last)).font(.headline.monospacedDigit())
                            Text(ageText(at: last.timestamp)).font(.caption).foregroundStyle(.secondary)
                        }
                        if list.count > 1, let prev = list.dropLast().last,
                           let a = last.value?.doubleValue, let b = prev.value?.doubleValue {
                            HStack {
                                Text("Change since \(prev.timestamp?.formatted(date: .abbreviated, time: .omitted) ?? "")").foregroundStyle(.secondary)
                                Spacer()
                                Text((a - b >= 0 ? "+" : "") + m.format(a - b)).monospacedDigit()
                            }
                            .font(.callout)
                        }
                    } else {
                        Text("No measurements yet").foregroundStyle(.secondary)
                    }
                    NavigationLink("All \(m.displayName.lowercased()) entries") { MetricDetailView(metric: m) }
                } header: {
                    HStack {
                        Text(m.displayName)
                        Spacer()
                        if !m.isFormula { Button("Log") { logging = m }.font(.caption.weight(.semibold)).textCase(nil) }
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if numeric.filter({ !$0.isFormula }).count > 1 {
                        Button { panel = true } label: { Label("Log measurements together", systemImage: "square.and.pencil") }
                    }
                    ReportButton(label: "Growth PDF", fileName: "\(title) – \(profile.displayName)") {
                        let start = entries.first?.timestamp ?? Date().addingTimeInterval(-365 * 86_400)
                        return ReportBuilder.metricHistory(profile: profile, metrics: numeric, from: start, to: Date(),
                                                           title: title, sessions: [])
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(object: $logging) { m in LogEntrySheet(metric: m) }
        .sheet(isPresented: $panel) { PanelLogSheet(metrics: numeric.filter { !$0.isFormula }, title: title) }
    }

    private func ageText(at date: Date?) -> String {
        guard let birth = profile.birthDate, let date else { return "" }
        let c = Calendar.current.dateComponents([.year, .month], from: birth, to: date)
        let y = c.year ?? 0, mo = c.month ?? 0
        return y > 0 ? "age \(y)y \(mo)m" : "age \(mo)m"
    }
}
