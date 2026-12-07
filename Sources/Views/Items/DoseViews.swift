import CoreData
import SwiftUI
import UIKit

/// One scheduled dose and whether it has been given.
struct DoseSlot: Identifiable {
    let item: Item
    let time: Date
    let log: DoseLog?
    var id: String { "\(item.objectID.uriRepresentation().absoluteString)-\(time.timeIntervalSince1970)" }
}

enum DoseSchedule {
    static func slots(for items: [Item], on day: Date) -> [DoseSlot] {
        items.flatMap { item in item.doseTimes(on: day).map { DoseSlot(item: item, time: $0, log: item.doseLog(scheduledAt: $0)) } }
            .sorted { $0.time < $1.time }
    }
}

/// Today's doses with a check-off button. Only shown when dose check-off is turned on.
struct DoseChecklist: View {
    @ObservedObject var profile: Profile
    var items: [Item]? = nil
    @Environment(\.managedObjectContext) private var ctx
    @FetchRequest private var logs: FetchedResults<DoseLog>   // keeps the list live as either phone checks off

    init(profile: Profile, items: [Item]? = nil) {
        self.profile = profile
        self.items = items
        let start = Calendar.current.startOfDay(for: Date())
        _logs = FetchRequest(sortDescriptors: [SortDescriptor(\.scheduledAt)],
                             predicate: NSPredicate(format: "item.profile == %@ AND scheduledAt >= %@", profile, start as NSDate))
    }

    var body: some View {
        let slots = DoseSchedule.slots(for: items ?? profile.activeItems, on: Date())
        if slots.isEmpty {
            Text("No doses to check off today").foregroundStyle(.secondary)
        }
        ForEach(slots) { slot in
            DoseRow(slot: slot)
        }
    }
}

struct DoseRow: View {
    let slot: DoseSlot
    @Environment(\.managedObjectContext) private var ctx

    var body: some View {
        HStack(spacing: 12) {
            Text(slot.time.formatted(date: .omitted, time: .shortened))
                .font(.callout.monospacedDigit()).frame(width: 72, alignment: .leading)
            ColorDot(hex: slot.item.colorHex)
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.item.displayName).font(.body.weight(.medium))
                Text(status).font(.caption).foregroundStyle(statusColor)
            }
            Spacer()
            if let log = slot.log {
                Button("Undo") { DataService.undoDose(log, in: ctx); PersistenceController.shared.save(ctx) }
                    .buttonStyle(.borderless).font(.caption)
            } else {
                Menu {
                    Button("Skipped") { record(given: false) }
                } label: {
                    Text("Given").font(.callout.weight(.semibold))
                } primaryAction: { record(given: true) }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("Mark \(slot.item.displayName) given")
            }
        }
    }

    private var status: String {
        if let log = slot.log {
            if log.skipped { return "Skipped" + (log.givenBy.map { " · \($0)" } ?? "") }
            return "Given \(log.givenAt?.formatted(date: .omitted, time: .shortened) ?? "")" + (log.givenBy.map { " by \($0)" } ?? "")
        }
        let dose = slot.item.regimen(on: slot.time)?.doseText ?? ""
        return slot.time < Date().addingTimeInterval(-30 * 60) ? "Not checked off · \(dose)" : dose
    }

    private var statusColor: Color {
        guard slot.log == nil else { return slot.log?.skipped == true ? .orange : .green }
        return slot.time < Date().addingTimeInterval(-30 * 60) ? .red : .secondary
    }

    private func record(given: Bool) {
        DataService.recordDose(of: slot.item, scheduledAt: slot.time, given: given, in: ctx)
        PersistenceController.shared.save(ctx)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// Recent dose history for one item.
struct DoseHistoryList: View {
    @ObservedObject var item: Item
    @FetchRequest private var logs: FetchedResults<DoseLog>

    init(item: Item) {
        self.item = item
        let req = NSFetchRequest<DoseLog>(entityName: "DoseLog")
        req.predicate = NSPredicate(format: "item == %@", item)
        req.sortDescriptors = [NSSortDescriptor(key: "scheduledAt", ascending: false)]
        req.fetchLimit = 30
        _logs = FetchRequest(fetchRequest: req)
    }

    var body: some View {
        ForEach(logs, id: \.objectID) { log in
            HStack {
                Text(log.scheduledAt?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                Spacer()
                Text(log.skipped ? "Skipped" : "Given \(log.givenAt?.formatted(date: .omitted, time: .shortened) ?? "")")
                    .foregroundStyle(log.skipped ? .orange : .secondary)
                if let by = log.givenBy { Text(by).font(.caption).foregroundStyle(.secondary) }
            }
            .font(.callout)
        }
    }
}
