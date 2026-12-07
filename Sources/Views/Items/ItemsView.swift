import CoreData
import SwiftUI

/// Meds / supplies / anything with doses and refills. The words come from profile settings.
struct ItemsView: View {
    @ObservedObject var profile: Profile
    let category: String?
    let title: String

    @Environment(\.managedObjectContext) private var ctx
    @FetchRequest private var items: FetchedResults<Item>
    @FetchRequest private var regimens: FetchedResults<Regimen>   // refresh on dose changes
    @FetchRequest private var fills: FetchedResults<Fill>         // refresh on refills
    @State private var creating = false
    @State private var showArchived = false

    init(profile: Profile, category: String?, title: String) {
        self.profile = profile
        self.category = category
        self.title = title
        var p = NSPredicate(format: "profile == %@", profile)
        if let category { p = NSPredicate(format: "profile == %@ AND category == %@", profile, category) }
        _items = FetchRequest(sortDescriptors: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)], predicate: p)
        _regimens = FetchRequest(sortDescriptors: [SortDescriptor(\.startDate)], predicate: NSPredicate(format: "item.profile == %@", profile))
        _fills = FetchRequest(sortDescriptors: [SortDescriptor(\.date)], predicate: NSPredicate(format: "item.profile == %@", profile))
    }

    private var settings: ProfileSettings { profile.settings }
    private var active: [Item] { items.filter { !$0.isArchived } }
    private var scheduled: [Item] {
        active.filter { !$0.isAsNeeded }.sorted {
            ($0.refillStatus().daysLeft ?? .greatestFiniteMagnitude) < ($1.refillStatus().daysLeft ?? .greatestFiniteMagnitude)
        }
    }
    private var asNeeded: [Item] { active.filter(\.isAsNeeded) }

    var body: some View {
        List {
            if active.isEmpty && !showArchived {
                ContentUnavailableView("No \(settings.itemPlural.lowercased()) yet", systemImage: "pills",
                                       description: Text("Add one with the + button."))
            }
            if !scheduled.isEmpty {
                Section("Scheduled") { ForEach(scheduled, id: \.objectID) { row($0) }.onMove(perform: move) }
            }
            if !asNeeded.isEmpty {
                Section("As needed") { ForEach(asNeeded, id: \.objectID) { row($0) } }
            }
            if showArchived {
                let archived = items.filter(\.isArchived)
                if !archived.isEmpty { Section("Stopped / archived") { ForEach(archived, id: \.objectID) { row($0) } } }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { creating = true } label: { Label("New \(settings.itemSingular.lowercased())", systemImage: "plus") }
                    ReportButton(label: "\(settings.itemPlural) list PDF (for ER / new team)",
                                 fileName: "\(settings.itemPlural) – \(profile.displayName)") {
                        ReportBuilder.itemList(profile: profile, items: active, title: "\(settings.itemPlural) list")
                    }
                    Toggle("Show stopped", isOn: $showArchived)
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $creating) { ItemEditor(profile: profile, item: nil, presetCategory: category) }
    }

    private func row(_ item: Item) -> some View {
        NavigationLink { ItemDetailView(item: item) } label: { ItemRow(item: item) }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        var list = scheduled
        list.move(fromOffsets: from, toOffset: to)
        for (i, item) in list.enumerated() { item.sortOrder = Int32(i) }
        PersistenceController.shared.save(ctx)
    }
}

struct ItemRow: View {
    @ObservedObject var item: Item

    var body: some View {
        let status = item.refillStatus()
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ColorDot(hex: item.colorHex)
                Text(item.displayName).font(.body.weight(.semibold))
                Spacer()
                if let left = status.daysLeft {
                    Text(left < 1 ? "Out today" : "\(Int(left.rounded(.down))) days left")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(urgency(status).color)
                } else if item.isAsNeeded, let exp = item.expiresAt {
                    Text("Expires \(exp.formatted(.dateTime.month(.abbreviated).year()))").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(item.currentRegimen?.doseText ?? "No dose set").font(.subheadline).foregroundStyle(.secondary)
            if let f = status.fractionRemaining {
                ProgressView(value: f).tint(urgency(status).color)
            }
            if let callBy = status.callByDate {
                Text(callBy < Date() ? "Refill now (was due \(callBy.formatted(date: .abbreviated, time: .omitted)))"
                                     : "Refill by \(callBy.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(urgency(status).color)
            }
        }
        .padding(.vertical, 2)
    }
}

enum Urgency {
    case now, soon, fine
    var color: Color {
        switch self {
        case .now: return .red
        case .soon: return .orange
        case .fine: return .secondary
        }
    }
}

func urgency(_ s: RefillCalculator.Status) -> Urgency {
    guard let callBy = s.callByDate else { return .fine }
    if callBy <= Date() { return .now }
    if callBy.timeIntervalSinceNow < 3 * 86_400 { return .soon }
    return .fine
}
