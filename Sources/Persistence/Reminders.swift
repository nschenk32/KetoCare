import CoreData
import Foundation
import UserNotifications

/// Schedules local notifications from shared data. Each phone schedules its own from the same synced
/// data, so reminders stay consistent without a server. iOS allows 64 pending; we keep the soonest 60.
@MainActor
enum ReminderScheduler {
    static let maxPending = 60

    enum Category {
        static let task = "TASK"
        static let logNumber = "LOG_NUMBER"
        static let logCount = "LOG_COUNT"
        static let general = "GENERAL"
        static let dose = "DOSE"
    }
    enum Action {
        static let taskDone = "TASK_DONE"
        static let logValue = "LOG_VALUE"
        static let logOne = "LOG_ONE"
        static let doseGiven = "DOSE_GIVEN"
    }

    struct Planned {
        let date: Date
        let id: String
        let title: String
        let body: String
        let category: String
        let userInfo: [String: String]
    }

    static func registerCategories() {
        let done = UNNotificationAction(identifier: Action.taskDone, title: "Mark done", options: [])
        let logValue = UNTextInputNotificationAction(identifier: Action.logValue, title: "Log value", options: [],
                                                     textInputButtonTitle: "Save", textInputPlaceholder: "Value")
        let logOne = UNNotificationAction(identifier: Action.logOne, title: "Log one", options: [])
        let given = UNNotificationAction(identifier: Action.doseGiven, title: "Given", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Category.task, actions: [done], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.logNumber, actions: [logValue], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.logCount, actions: [logOne], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.general, actions: [], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.dose, actions: [given], intentIdentifiers: [], options: []),
        ])
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Rebuilds all pending notifications for the given profiles.
    static func reschedule(profiles: [Profile], now: Date = Date()) {
        var planned: [Planned] = []
        for p in profiles { planned += plan(for: p, now: now) }
        planned.sort { $0.date < $1.date }

        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for item in planned.prefix(maxPending) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.categoryIdentifier = item.category
            content.userInfo = item.userInfo
            content.threadIdentifier = item.userInfo["profile"] ?? "carelog"
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
    }

    static func plan(for profile: Profile, now: Date) -> [Planned] {
        let settings = profile.settings
        let pid = profile.uuid?.uuidString ?? ""
        let horizon = now.addingTimeInterval(7 * 86_400)
        let cal = Calendar.current
        var out: [Planned] = []

        // Tasks / appointments
        for task in profile.allTasks where task.remindMinutesBefore >= 0 {
            for occ in task.openOccurrences(from: now, to: horizon) {
                let fire = occ.addingTimeInterval(-Double(task.remindMinutesBefore) * 60)
                guard fire > now else { continue }
                let when = task.isAllDay ? occ.formatted(date: .abbreviated, time: .omitted)
                                         : occ.formatted(date: .abbreviated, time: .shortened)
                out.append(Planned(date: fire, id: "task.\(task.uuid?.uuidString ?? "").\(Int(occ.timeIntervalSince1970))",
                                   title: task.displayTitle, body: [when, task.location].compactMap { $0 }.joined(separator: " · "),
                                   category: Category.task,
                                   userInfo: ["profile": pid, "task": task.uuid?.uuidString ?? "", "occurrence": "\(occ.timeIntervalSince1970)"]))
            }
        }

        // Scheduled doses (only when dose check-off is on), for today and tomorrow.
        if settings.doseTrackingEnabled {
            let tracked = profile.activeItems.filter(\.trackDoses)
            for dayOffset in 0...1 {
                let day = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
                for item in tracked {
                    for time in item.doseTimes(on: day) where time > now && item.doseLog(scheduledAt: time) == nil {
                        out.append(Planned(date: time, id: "dose.\(item.uuid?.uuidString ?? "").\(Int(time.timeIntervalSince1970))",
                                           title: "Dose: \(item.displayName)",
                                           body: item.regimen(on: time)?.doseText ?? "",
                                           category: Category.dose,
                                           userInfo: ["profile": pid, "item": item.uuid?.uuidString ?? "", "scheduled": "\(time.timeIntervalSince1970)"]))
                    }
                }
            }
        }

        // Refills
        for item in profile.activeItems {
            let status = item.refillStatus(now: now)
            guard let callBy = status.callByDate, let runOut = status.runOutDate, runOut > now else { continue }
            var fire = cal.date(bySettingHour: settings.refillReminderHour, minute: 0, second: 0, of: callBy) ?? callBy
            var overdue = false
            if fire <= now {
                overdue = true
                let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now
                fire = cal.date(bySettingHour: settings.refillReminderHour, minute: 0, second: 0, of: tomorrow) ?? tomorrow
            }
            out.append(Planned(date: fire, id: "refill.\(item.uuid?.uuidString ?? "")",
                               title: overdue ? "Refill overdue: \(item.displayName)" : "Time to refill \(item.displayName)",
                               body: "Runs out \(runOut.formatted(date: .abbreviated, time: .omitted))",
                               category: Category.general, userInfo: ["profile": pid]))
        }

        // Metric check-ins: mode rules while a mode is active, otherwise each metric's own interval.
        let session = profile.activeSession
        var intervals: [(MetricDefinition, Int)] = []
        if let session, let mode = session.mode {
            for rule in mode.allRules where rule.intervalMinutes > 0 {
                if let m = rule.metric { intervals.append((m, Int(rule.intervalMinutes))) }
            }
            if mode.checkInIntervalMinutes > 0 {
                let times = series(from: session.startedAt ?? now, every: Int(mode.checkInIntervalMinutes), now: now,
                                   until: now.addingTimeInterval(86_400), settings: settings)
                for t in times {
                    out.append(Planned(date: t, id: "mode.\(session.uuid?.uuidString ?? "").\(Int(t.timeIntervalSince1970))",
                                       title: "\(mode.displayName) check-in",
                                       body: (mode.checkInMessage?.isEmpty == false ? mode.checkInMessage! : "Time to log how things are going."),
                                       category: Category.general, userInfo: ["profile": pid]))
                }
            }
        } else {
            for m in profile.activeMetrics where m.reminderIntervalMinutes > 0 { intervals.append((m, Int(m.reminderIntervalMinutes))) }
        }
        for (metric, minutes) in intervals {
            let base = metric.latestEntry?.timestamp ?? session?.startedAt ?? now
            let times = series(from: base, every: minutes, now: now, until: now.addingTimeInterval(86_400), settings: settings)
            let category: String
            switch metric.kind {
            case .count: category = Category.logCount
            case .number, .amount, .duration: category = Category.logNumber
            default: category = Category.general
            }
            for t in times {
                out.append(Planned(date: t, id: "metric.\(metric.uuid?.uuidString ?? "").\(Int(t.timeIntervalSince1970))",
                                   title: "Log \(metric.displayName)",
                                   body: metric.latestEntry.map { "Last: \(metric.format($0)) · \($0.timestamp?.formatted(date: .omitted, time: .shortened) ?? "")" } ?? "Nothing logged yet",
                                   category: category, userInfo: ["profile": pid, "metric": metric.uuid?.uuidString ?? ""]))
            }
        }
        return out
    }

    /// Times every `minutes` after `from`, from now until `until`, skipping quiet hours.
    static func series(from: Date, every minutes: Int, now: Date, until: Date, settings: ProfileSettings) -> [Date] {
        guard minutes >= 5 else { return [] }
        let step = Double(minutes) * 60
        var t = from.addingTimeInterval(step)
        if t <= now {
            let missed = ceil(now.timeIntervalSince(t) / step)
            t = t.addingTimeInterval(missed * step)
            if t <= now { t = t.addingTimeInterval(step) }
        }
        var out: [Date] = []
        while t <= until && out.count < 24 {
            if !settings.isQuiet(t) { out.append(t) }
            t = t.addingTimeInterval(step)
        }
        return out
    }
}

/// Handles taps and actions on notifications (log from the lock screen, mark a task done).
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationHandler()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo as? [String: String] ?? [:]
        let action = response.actionIdentifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        Task { @MainActor in
            let ctx = PersistenceController.shared.viewContext
            switch action {
            case ReminderScheduler.Action.taskDone:
                if let id = info["task"], let task: CareTask = Self.fetch(id, in: ctx) {
                    let occ = info["occurrence"].flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
                    DataService.markDone(task, occurrence: occ)
                }
            case ReminderScheduler.Action.logValue:
                if let id = info["metric"], let metric: MetricDefinition = Self.fetch(id, in: ctx),
                   let value = text.flatMap(ValueFormat.parse) {
                    DataService.log(metric, value: value, in: ctx)
                }
            case ReminderScheduler.Action.doseGiven:
                if let id = info["item"], let item: Item = Self.fetch(id, in: ctx),
                   let t = info["scheduled"].flatMap(Double.init) {
                    DataService.recordDose(of: item, scheduledAt: Date(timeIntervalSince1970: t), given: true, in: ctx)
                }
            case ReminderScheduler.Action.logOne:
                if let id = info["metric"], let metric: MetricDefinition = Self.fetch(id, in: ctx) {
                    DataService.log(metric, value: 1, in: ctx)
                }
            default: break
            }
            PersistenceController.shared.save()
            completionHandler()
        }
    }

    static func fetch<T: NSManagedObject>(_ uuid: String, in ctx: NSManagedObjectContext) -> T? {
        guard let u = UUID(uuidString: uuid) else { return nil }
        let req = NSFetchRequest<T>(entityName: String(describing: T.self))
        req.predicate = NSPredicate(format: "uuid == %@", u as CVarArg)
        req.fetchLimit = 1
        return try? ctx.fetch(req).first
    }
}
