import SwiftUI
import UIKit

/// One row in "Upcoming": a task occurrence, a refill due, or an event pulled from a calendar.
struct UpcomingItem: Identifiable {
    enum Kind {
        case task(CareTask, Date)
        case refill(Item)
        case external(CalendarSync.ExternalEvent)
    }
    let id: String
    let date: Date
    let title: String
    let subtitle: String
    let tag: String
    let colorHex: String?
    let kind: Kind
    var isOverdue: Bool { date < Calendar.current.startOfDay(for: Date()) }
}

@MainActor
enum UpcomingBuilder {
    static func build(profile: Profile, days: Int, includeExternal: Bool = true, category: String? = nil) -> [UpcomingItem] {
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? now
        var out: [UpcomingItem] = []

        for task in profile.allTasks where category == nil || task.category == category {
            // Overdue one-offs are included by openOccurrences; repeating ones show from today.
            for occ in task.openOccurrences(from: start, to: end) {
                out.append(UpcomingItem(
                    id: "t\(task.objectID.uriRepresentation().absoluteString)\(occ.timeIntervalSince1970)",
                    date: occ, title: task.displayTitle,
                    subtitle: task.isAllDay ? occ.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                            : occ.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()),
                    tag: task.category ?? "Task", colorHex: task.metric?.colorHex, kind: .task(task, occ)))
            }
        }

        if category == nil {
            for item in profile.activeItems {
                let s = item.refillStatus(now: now)
                guard let callBy = s.callByDate, callBy <= end else { continue }
                out.append(UpcomingItem(
                    id: "r\(item.objectID.uriRepresentation().absoluteString)", date: callBy,
                    title: "Refill \(item.displayName)",
                    subtitle: "Runs out \(s.runOutDate?.formatted(date: .abbreviated, time: .omitted) ?? "")",
                    tag: "Refill", colorHex: item.colorHex, kind: .refill(item)))
            }
            if includeExternal {
                for e in CalendarSync.shared.externalEvents(from: start, to: end) {
                    out.append(UpcomingItem(
                        id: "e\(e.id)", date: e.start, title: e.title,
                        subtitle: (e.isAllDay ? e.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                              : e.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
                                  + " · \(e.calendarTitle)",
                        tag: "Calendar", colorHex: e.colorHex, kind: .external(e)))
                }
            }
        }
        return out.sorted { $0.date < $1.date }
    }
}

/// Row with a done button for tasks, used on Home and in Tasks.
struct UpcomingRow: View {
    let item: UpcomingItem
    let profile: Profile
    @Environment(\.managedObjectContext) private var ctx
    @State private var importing = false

    var body: some View {
        HStack(spacing: 12) {
            switch item.kind {
            case .task(let task, let occ):
                Button {
                    DataService.markDone(task, occurrence: occ)
                    PersistenceController.shared.save(ctx)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } label: { Image(systemName: "circle").font(.title2).foregroundStyle(.secondary) }
                .buttonStyle(.borderless)
                .accessibilityLabel("Mark \(item.title) done")
            case .refill:
                Image(systemName: "arrow.clockwise.circle").font(.title2).foregroundStyle(.orange)
            case .external:
                Image(systemName: "calendar").font(.title2).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    ColorDot(hex: item.colorHex, size: 9)
                    Text(item.title).font(.body.weight(.medium))
                }
                Text(item.subtitle).font(.caption).foregroundStyle(item.isOverdue ? .red : .secondary)
            }
            Spacer()
            Text(item.tag).font(.caption2.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.secondary.opacity(0.15), in: Capsule())
            if case .external = item.kind {
                Button { importing = true } label: { Image(systemName: "plus.circle") }
                    .buttonStyle(.borderless).accessibilityLabel("Add to app")
            }
        }
        .confirmationDialog("Add \"\(item.title)\" to the app?", isPresented: $importing, titleVisibility: .visible) {
            Button("Add as shared appointment") {
                if case .external(let e) = item.kind {
                    let t = DataService.makeTask(title: e.title, due: e.start, for: profile, in: ctx)
                    t.category = "Appointment"; t.isAllDay = e.isAllDay; t.location = e.location; t.remindMinutesBefore = 60
                    PersistenceController.shared.save(ctx)
                }
            }
        } message: { Text("It will sync to everyone sharing this profile and get reminders.") }
    }
}
