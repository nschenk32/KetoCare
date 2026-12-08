import CoreData
import PhotosUI
import SwiftUI
import UIKit

struct HomeView: View {
    @ObservedObject var profile: Profile
    @Environment(\.managedObjectContext) private var ctx
    // These fetches keep Home live as anyone logs, completes tasks or changes doses.
    @FetchRequest private var recent: FetchedResults<LogEntry>
    @FetchRequest private var tasks: FetchedResults<CareTask>
    @FetchRequest private var sessions: FetchedResults<ModeSession>
    @FetchRequest private var fills: FetchedResults<Fill>
    @FetchRequest private var regimens: FetchedResults<Regimen>
    @State private var logging: MetricDefinition?
    @State private var newTask = false
    @State private var editingTask: CareTask?

    init(profile: Profile) {
        self.profile = profile
        let p = NSPredicate(format: "profile == %@", profile)
        let req = NSFetchRequest<LogEntry>(entityName: "LogEntry")
        req.predicate = p
        req.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
        req.fetchLimit = 8
        _recent = FetchRequest(fetchRequest: req)
        _tasks = FetchRequest(sortDescriptors: [SortDescriptor(\.dueDate)], predicate: p)
        _sessions = FetchRequest(sortDescriptors: [SortDescriptor(\.startedAt, order: .reverse)], predicate: p)
        _fills = FetchRequest(sortDescriptors: [SortDescriptor(\.date)], predicate: NSPredicate(format: "item.profile == %@", profile))
        _regimens = FetchRequest(sortDescriptors: [SortDescriptor(\.startDate)], predicate: NSPredicate(format: "item.profile == %@", profile))
    }

    private var settings: ProfileSettings { profile.settings }
    private var activeSession: ModeSession? { sessions.first { $0.endedAt == nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                modeBanner
                summaryCards
                doses
                upcoming
                activity
            }
            .padding()
            .readableWidth()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { newTask = true } label: { Label("New task / appointment", systemImage: "calendar.badge.plus") }
                    Divider()
                    ForEach(profile.activeMetrics.filter { !$0.isFormula }, id: \.objectID) { m in
                        Button { logging = m } label: { Label("Log \(m.displayName)", systemImage: m.iconName ?? "plus") }
                    }
                } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                .accessibilityLabel("Add")
            }
        }
        .sheet(object: $logging) { m in LogEntrySheet(metric: m) }
        .sheet(isPresented: $newTask) { TaskEditor(profile: profile, task: nil) }
        .sheet(object: $editingTask) { t in TaskEditor(profile: profile, task: t) }
        .refreshable { BackgroundRefresher.shared.refreshNow() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ProfilePhoto(profile: profile, size: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(Date().formatted(.dateTime.weekday(.wide).month().day())).font(.subheadline).foregroundStyle(.secondary)
                Text(profile.displayName).font(.largeTitle.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }

    @ViewBuilder private var modeBanner: some View {
        if let s = activeSession, let mode = s.mode {
            let tint = HexColor.color(mode.colorHex) ?? .orange
            HStack {
                SymbolImage(name: mode.iconName, fallback: "flag")
                VStack(alignment: .leading) {
                    Text("\(mode.displayName) is on").font(.headline)
                    Text("Since \(s.startedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")").font(.caption)
                }
                Spacer()
                Button("End") { DataService.end(s); PersistenceController.shared.save(ctx) }.buttonStyle(.bordered).tint(.white)
            }
            .foregroundStyle(.white)
            .padding(14)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 14))
        } else if !profile.allModes.isEmpty {
            HStack {
                ForEach(profile.allModes, id: \.objectID) { mode in
                    Button { DataService.start(mode, in: ctx); PersistenceController.shared.save(ctx) } label: {
                        Label("Start \(mode.displayName.lowercased())", systemImage: mode.iconName ?? "flag")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(HexColor.color(mode.colorHex) ?? .orange)
                }
            }
        }
    }

    @ViewBuilder private var summaryCards: some View {
        let metrics = settings.homeMetricKeys.compactMap { profile.metric(forKey: $0) }.filter { !$0.isArchived }
        if !metrics.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 10)], spacing: 10) {
                ForEach(metrics, id: \.objectID) { m in
                    NavigationLink { MetricDetailView(metric: m) } label: { SummaryCard(metric: m) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var doses: some View {
        if settings.doseTrackingEnabled && profile.activeItems.contains(where: \.trackDoses) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Today's doses").font(.title3.weight(.bold))
                Card(padding: 12) { DoseChecklist(profile: profile) }
            }
        }
    }

    private var upcoming: some View {
        let items = UpcomingBuilder.build(profile: profile, days: settings.upcomingDays)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Next \(settings.upcomingDays) days").font(.title3.weight(.bold))
                Spacer()
                NavigationLink("All tasks") { TasksView(profile: profile, category: nil, title: "Tasks") }.font(.callout)
            }
            Card(padding: 4) {
                if items.isEmpty {
                    Text("Nothing coming up").foregroundStyle(.secondary).padding(10)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    UpcomingRow(item: item, profile: profile)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .contentShape(Rectangle())
                        .onTapGesture { if case .task(let t, _) = item.kind { editingTask = t } }
                    if i < items.count - 1 { Divider().padding(.leading, 48) }
                }
            }
        }
    }

    @ViewBuilder private var activity: some View {
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Recent").font(.title3.weight(.bold))
                Card(padding: 12) {
                    ForEach(recent, id: \.objectID) { e in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.metric?.displayName ?? "–").font(.subheadline.weight(.medium))
                                Text([e.timestamp?.relativeShort, e.loggedBy.map { "by \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let m = e.metric { Text(m.format(e)).font(.subheadline.monospacedDigit().weight(.semibold)) }
                        }
                    }
                }
            }
        }
    }
}

struct SummaryCard: View {
    @ObservedObject var metric: MetricDefinition

    var body: some View {
        let isTotal = metric.aggregation == .sum || metric.aggregation == .count
        let value: Double? = isTotal ? metric.aggregate(on: Date()) : metric.latestEntry?.value?.doubleValue
        VStack(alignment: .leading, spacing: 3) {
            Text(metric.displayName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(metric.kind.isNumeric ? metric.format(value, withUnit: false) : (metric.latestEntry.map { metric.format($0) } ?? "–"))
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(metric.isOutOfAlertRange(value) ? Color.red : (HexColor.color(metric.colorHex) ?? .primary))
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(isTotal ? "today" + (metric.unit.map { " · \($0)" } ?? "")
                         : [metric.unit, metric.latestEntry?.timestamp?.formatted(date: .omitted, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ProfilePhoto: View {
    @ObservedObject var profile: Profile
    var size: CGFloat = 64

    var body: some View {
        Group {
            if let data = profile.photo, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
