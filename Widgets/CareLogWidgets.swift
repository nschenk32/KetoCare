import AppIntents
import CoreData
import SwiftUI
import WidgetKit

// Home screen and lock screen widgets. They read the shared database and log through
// LogMetricIntent, so a tap on a quick-log button saves without opening the app.

struct CareSnapshot: TimelineEntry {
    struct Card: Hashable { let name: String; let value: String; let detail: String; let colorHex: String?; let alert: Bool }
    struct Quick: Hashable { let metric: MetricEntity; let icon: String; let colorHex: String? }
    struct Next: Hashable { let time: Date; let title: String; let colorHex: String? }

    let date: Date
    var locked = false
    var hasProfile = true
    var modeName: String?
    var modeColorHex: String?
    var cards: [Card] = []
    var quick: [Quick] = []
    var next: [Next] = []

    static let placeholder = CareSnapshot(
        date: Date(), cards: [Card(name: "Reading", value: "–", detail: "", colorHex: nil, alert: false)],
        next: [Next(time: Date().addingTimeInterval(3600), title: "Next task", colorHex: nil)])
}

extension MetricEntity: Hashable {
    static func == (a: MetricEntity, b: MetricEntity) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct CareProvider: TimelineProvider {
    func placeholder(in context: Context) -> CareSnapshot { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (CareSnapshot) -> Void) {
        Task { @MainActor in completion(Self.build()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CareSnapshot>) -> Void) {
        Task { @MainActor in
            let snap = Self.build()
            // Refresh at the next upcoming item or in 30 minutes, whichever is sooner.
            let next = min(snap.next.first?.time ?? .distantFuture, Date().addingTimeInterval(1800))
            completion(Timeline(entries: [snap], policy: .after(max(next, Date().addingTimeInterval(300)))))
        }
    }

    @MainActor
    static func build(now: Date = Date()) -> CareSnapshot {
        if SharedDefaults.store.bool(forKey: SharedDefaults.Key.appLockEnabled) {
            return CareSnapshot(date: now, locked: true)
        }
        PersistenceController.shared.viewContext.refreshAllObjects()
        guard let profile = IntentSupport.currentProfile() else { return CareSnapshot(date: now, hasProfile: false) }
        let settings = profile.settings
        var snap = CareSnapshot(date: now)

        if let s = profile.activeSession, let mode = s.mode {
            snap.modeName = mode.displayName
            snap.modeColorHex = mode.colorHex
        }

        for key in settings.homeMetricKeys {
            guard let m = profile.metric(forKey: key), !m.isArchived else { continue }
            let total = m.aggregation == .sum || m.aggregation == .count
            let v: Double? = total ? m.aggregate(on: now) : m.latestEntry?.value?.doubleValue
            let detail = total ? "today" : (m.latestEntry?.timestamp?.formatted(date: .omitted, time: .shortened) ?? "")
            let text = m.kind.isNumeric ? m.format(v, withUnit: false) : (m.latestEntry.map { m.format($0) } ?? "–")
            snap.cards.append(.init(name: m.displayName, value: text, detail: detail, colorHex: m.colorHex, alert: m.isOutOfAlertRange(v)))
        }

        // Quick-log buttons: the active mode's count metrics, else count metrics on Home.
        let candidates = profile.activeSession?.mode?.quickLogMetrics ?? settings.homeMetricKeys.compactMap { profile.metric(forKey: $0) }
        snap.quick = candidates.filter { $0.kind == .count }.prefix(4).map {
            .init(metric: MetricEntity($0), icon: $0.iconName ?? "plus.circle", colorHex: $0.colorHex)
        }

        // Next up: tasks, tracked doses and refills in the next two days.
        let horizon = now.addingTimeInterval(2 * 86_400)
        var next: [CareSnapshot.Next] = []
        for t in profile.allTasks {
            for occ in t.openOccurrences(from: now, to: horizon) where occ >= now {
                next.append(.init(time: occ, title: t.displayTitle, colorHex: t.metric?.colorHex))
            }
        }
        if settings.doseTrackingEnabled {
            for item in profile.activeItems where item.trackDoses {
                for day in [now, horizon.addingTimeInterval(-86_400)] {
                    for time in item.doseTimes(on: day) where time >= now && time <= horizon && item.doseLog(scheduledAt: time) == nil {
                        next.append(.init(time: time, title: item.displayName, colorHex: item.colorHex))
                    }
                }
            }
        }
        for item in profile.activeItems {
            if let callBy = item.refillStatus(now: now).callByDate, callBy <= horizon {
                next.append(.init(time: max(callBy, now), title: "Refill \(item.displayName)", colorHex: item.colorHex))
            }
        }
        snap.next = Array(Set(next)).sorted { $0.time < $1.time }.prefix(5).map { $0 }
        return snap
    }
}

// MARK: Views

struct CareWidgetView: View {
    let entry: CareSnapshot
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if entry.locked {
                VStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.title2)
                    Text("CareLog is locked").font(.caption)
                }
                .foregroundStyle(.secondary)
            } else if !entry.hasProfile {
                Text("Open CareLog to set up").font(.caption).foregroundStyle(.secondary)
            } else {
                switch family {
                case .accessoryRectangular: accessory
                case .systemSmall: small
                case .systemLarge: large
                default: medium
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var modeBadge: some View {
        Group {
            if let mode = entry.modeName {
                Text(mode).font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
                    .background((HexColor.color(entry.modeColorHex) ?? .orange).opacity(0.25), in: Capsule())
            }
        }
    }

    private func card(_ c: CareSnapshot.Card) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(c.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Text(c.value).font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(c.alert ? Color.red : (HexColor.color(c.colorHex) ?? .primary))
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(c.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nextRow(_ n: CareSnapshot.Next) -> some View {
        HStack(spacing: 6) {
            Circle().fill(HexColor.color(n.colorHex) ?? .accentColor).frame(width: 6, height: 6)
            Text(n.title).font(.caption).lineLimit(1)
            Spacer(minLength: 4)
            Text(n.time, style: .time).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private var quickButtons: some View {
        HStack(spacing: 6) {
            ForEach(entry.quick, id: \.self) { q in
                Button(intent: LogMetricIntent(metric: q.metric)) {
                    VStack(spacing: 2) {
                        Image(systemName: q.icon).font(.callout)
                        Text(q.metric.name).font(.system(size: 9, weight: .semibold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .tint(HexColor.color(q.colorHex) ?? .accentColor)
            }
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            modeBadge
            if let c = entry.cards.first { card(c) }
            Spacer(minLength: 0)
            if let n = entry.next.first { nextRow(n) } else { Text("Nothing coming up").font(.caption2).foregroundStyle(.secondary) }
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach(entry.cards.prefix(3), id: \.self) { card($0) }
                modeBadge
            }
            if !entry.quick.isEmpty { quickButtons } else if let n = entry.next.first { nextRow(n) }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ForEach(entry.cards.prefix(3), id: \.self) { card($0) }
                modeBadge
            }
            if !entry.quick.isEmpty { quickButtons }
            Divider()
            Text("Next up").font(.caption.weight(.semibold))
            if entry.next.isEmpty { Text("Nothing in the next two days").font(.caption).foregroundStyle(.secondary) }
            ForEach(entry.next, id: \.self) { nextRow($0) }
            Spacer(minLength: 0)
        }
    }

    private var accessory: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let n = entry.next.first {
                Text(n.time, style: .time).font(.headline)
                Text(n.title).font(.caption).lineLimit(2)
            } else if let c = entry.cards.first {
                Text(c.name).font(.caption)
                Text(c.value).font(.headline)
            } else {
                Text("CareLog").font(.caption)
            }
        }
    }
}

struct CareWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CareLogSummary", provider: CareProvider()) { CareWidgetView(entry: $0) }
            .configurationDisplayName("CareLog")
            .description("Your Home cards, quick-log buttons and what's next.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

@main
struct CareLogWidgets: WidgetBundle {
    var body: some Widget { CareWidget() }
}
