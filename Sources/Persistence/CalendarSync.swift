import EventKit
import Foundation

/// Two-way bridge to the iPhone's calendars (Apple, and any Google/Exchange account added to iOS).
///
/// Push: each task becomes ONE calendar event (repeating tasks use a recurrence rule). Every event is
/// tagged with a URL holding the task's permanent id, and the calendar is searched for that tag before
/// writing, so several phones can sync to the same shared calendar without creating duplicates.
///
/// Pull: events from calendars the person picks are shown read-only in the app and can be copied in
/// as tasks. Events carrying our tag are skipped, so nothing loops back.
@MainActor
final class CalendarSync: ObservableObject {
    static let shared = CalendarSync()

    let store = EKEventStore()
    private static let tagScheme = "carelog"
    private let defaults = UserDefaults.standard

    @Published private(set) var authorized = false

    // Per-device preferences
    var pushCalendarID: String? {
        get { defaults.string(forKey: "calendar.push") }
        set { defaults.set(newValue, forKey: "calendar.push"); objectWillChange.send() }
    }
    var pullCalendarIDs: [String] {
        get { defaults.stringArray(forKey: "calendar.pull") ?? [] }
        set { defaults.set(newValue, forKey: "calendar.pull"); objectWillChange.send() }
    }
    var pushEnabled: Bool { authorized && pushCalendar != nil }

    init() { refreshAuthorization() }

    func refreshAuthorization() {
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    func requestAccess() async -> Bool {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        refreshAuthorization()
        return granted
    }

    var writableCalendars: [EKCalendar] {
        store.calendars(for: .event).filter(\.allowsContentModifications).sorted { $0.title < $1.title }
    }
    var allCalendars: [EKCalendar] { store.calendars(for: .event).sorted { $0.title < $1.title } }

    private var pushCalendar: EKCalendar? {
        pushCalendarID.flatMap { store.calendar(withIdentifier: $0) }
    }

    // MARK: Tags

    static func tag(for task: CareTask) -> URL? {
        guard let id = task.uuid?.uuidString else { return nil }
        return URL(string: "\(tagScheme)://task/\(id)")
    }

    static func isOurs(_ event: EKEvent) -> Bool { event.url?.scheme == tagScheme }

    private func taggedEvents(in calendar: EKCalendar) -> [String: [EKEvent]] {
        let start = Calendar.current.date(byAdding: .year, value: -1, to: Date())!
        let end = Calendar.current.date(byAdding: .year, value: 2, to: Date())!
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        var out: [String: [EKEvent]] = [:]
        for e in store.events(matching: predicate) where Self.isOurs(e) {
            guard let key = e.url?.absoluteString else { continue }
            // Recurring events appear once per occurrence; keep one per series.
            if out[key]?.contains(where: { $0.eventIdentifier == e.eventIdentifier }) == true { continue }
            out[key, default: []].append(e)
        }
        return out
    }

    // MARK: Push

    /// Makes the push calendar match the profile's tasks. Safe to call often.
    func push(tasks: [CareTask], profileName: String) {
        guard authorized, let calendar = pushCalendar else { return }
        var existing = taggedEvents(in: calendar)
        var wanted = Set<String>()

        for task in tasks {
            guard let url = Self.tag(for: task), let due = task.dueDate else { continue }
            let key = url.absoluteString
            let finishedOneOff = !task.recurrence.isRepeating && task.completedAt != nil
            if finishedOneOff { continue }
            wanted.insert(key)

            var matches = existing[key] ?? []
            // Clean up duplicates created by two phones at once: keep the oldest.
            matches.sort { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
            for dup in matches.dropFirst() { try? store.remove(dup, span: .futureEvents, commit: false) }

            let event = matches.first ?? EKEvent(eventStore: store)
            event.calendar = calendar
            event.title = task.displayTitle
            event.url = url
            event.isAllDay = task.isAllDay
            event.startDate = due
            event.endDate = task.isAllDay ? due : due.addingTimeInterval(3600)
            event.location = task.location
            event.notes = [task.category, task.notes, "Added by CareLog for \(profileName)"]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            event.recurrenceRules = recurrenceRules(for: task.recurrence)
            event.alarms = task.remindMinutesBefore >= 0 ? [EKAlarm(relativeOffset: -Double(task.remindMinutesBefore) * 60)] : nil
            try? store.save(event, span: .futureEvents, commit: false)
            existing[key] = nil
        }

        // Tasks that were deleted in the app: remove their events.
        for (key, events) in existing where !wanted.contains(key) {
            for e in events { try? store.remove(e, span: .futureEvents, commit: false) }
        }
        try? store.commit()
    }

    private func recurrenceRules(for r: Recurrence) -> [EKRecurrenceRule]? {
        let freq: EKRecurrenceFrequency
        switch r.unit {
        case .none: return nil
        case .day: freq = .daily
        case .week: freq = .weekly
        case .month: freq = .monthly
        }
        return [EKRecurrenceRule(recurrenceWith: freq, interval: r.interval, end: nil)]
    }

    // MARK: Pull

    struct ExternalEvent: Identifiable, Hashable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let location: String?
        let calendarTitle: String
        let colorHex: String?
    }

    func externalEvents(from: Date, to: Date) -> [ExternalEvent] {
        guard authorized else { return [] }
        let calendars = pullCalendarIDs.compactMap { store.calendar(withIdentifier: $0) }
            .filter { $0.calendarIdentifier != pushCalendarID }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        return store.events(matching: predicate)
            .filter { !Self.isOurs($0) }
            .map { e in
                ExternalEvent(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                              title: e.title ?? "Event", start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                              location: e.location, calendarTitle: e.calendar.title,
                              colorHex: e.calendar.cgColor.flatMap { HexColor.string(from: $0) })
            }
            .sorted { $0.start < $1.start }
    }
}
