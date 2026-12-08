import CoreData
import SwiftUI

/// Tasks and appointments, optionally filtered to one category (e.g. a tab just for "Appointment").
struct TasksView: View {
    @ObservedObject var profile: Profile
    let category: String?
    let title: String
    @Environment(\.managedObjectContext) private var ctx
    @FetchRequest private var tasks: FetchedResults<CareTask>
    @State private var creating = false
    @State private var editing: CareTask?
    @State private var showDone = false

    init(profile: Profile, category: String?, title: String) {
        self.profile = profile
        self.category = category
        self.title = title
        var p = NSPredicate(format: "profile == %@", profile)
        if let category { p = NSPredicate(format: "profile == %@ AND category == %@", profile, category) }
        _tasks = FetchRequest(sortDescriptors: [SortDescriptor(\.dueDate)], predicate: p)
    }

    var body: some View {
        let upcoming = UpcomingBuilder.build(profile: profile, days: 60, includeExternal: false, category: category)
            .filter { if case .task = $0.kind { return true }; return false }
        List {
            Section("Coming up") {
                if upcoming.isEmpty { Text("Nothing scheduled").foregroundStyle(.secondary) }
                ForEach(upcoming) { item in
                    UpcomingRow(item: item, profile: profile)
                        .contentShape(Rectangle())
                        .onTapGesture { if case .task(let t, _) = item.kind { editing = t } }
                }
            }
            Section("Repeating") {
                ForEach(tasks.filter { $0.recurrence.isRepeating }, id: \.objectID) { t in
                    Button { editing = t } label: {
                        VStack(alignment: .leading) {
                            Text(t.displayTitle).foregroundStyle(.primary)
                            Text(t.recurrence.displayName).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if showDone {
                Section("Done") {
                    ForEach(tasks.filter { $0.completedAt != nil }, id: \.objectID) { t in
                        Button { editing = t } label: {
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                Text(t.displayTitle).foregroundStyle(.secondary)
                                Spacer()
                                Text(t.completedAt?.formatted(date: .abbreviated, time: .omitted) ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { creating = true } label: { Label("New", systemImage: "plus") }
                    Toggle("Show done", isOn: $showDone)
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $creating) { TaskEditor(profile: profile, task: nil, presetCategory: category) }
        .sheet(object: $editing) { t in TaskEditor(profile: profile, task: t) }
    }
}

struct TaskEditor: View {
    @ObservedObject var profile: Profile
    let task: CareTask?
    var presetCategory: String? = nil
    var presetDate: Date? = nil

    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var category = ""
    @State private var due = Date()
    @State private var allDay = false
    @State private var unit: Recurrence.Unit = .none
    @State private var interval = 1
    @State private var remind = -1
    @State private var location = ""
    @State private var notes = ""
    @State private var metric: MetricDefinition?
    @State private var done = false

    private let reminderOptions = [-1, 0, 15, 30, 60, 120, 1440]
    private func reminderLabel(_ m: Int) -> String {
        switch m {
        case -1: return "None"
        case 0: return "At time"
        case 1440: return "1 day before"
        default: return m < 60 ? "\(m) min before" : "\(m / 60) hr before"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (e.g. Keto clinic, Check ketones)", text: $title)
                    Picker("Category", selection: $category) {
                        Text("None").tag("")
                        ForEach(profile.settings.taskCategories, id: \.self) { Text($0).tag($0) }
                        if !category.isEmpty && !profile.settings.taskCategories.contains(category) { Text(category).tag(category) }
                    }
                }
                Section {
                    Toggle("All day", isOn: $allDay)
                    DatePicker(unit == .none ? "When" : "Starts", selection: $due,
                               displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    Picker("Repeat", selection: $unit) {
                        Text("Never").tag(Recurrence.Unit.none)
                        Text("Daily").tag(Recurrence.Unit.day)
                        Text("Weekly").tag(Recurrence.Unit.week)
                        Text("Monthly").tag(Recurrence.Unit.month)
                    }
                    if unit != .none { Stepper("Every \(interval)", value: $interval, in: 1...52) }
                    Picker("Reminder", selection: $remind) { ForEach(reminderOptions, id: \.self) { Text(reminderLabel($0)).tag($0) } }
                }
                Section {
                    Picker("Opens metric", selection: $metric) {
                        Text("None").tag(MetricDefinition?.none)
                        ForEach(profile.activeMetrics.filter { !$0.isFormula }, id: \.objectID) { Text($0.displayName).tag(Optional($0)) }
                    }
                    TextField("Location", text: $location)
                    TextField("Notes", text: $notes, axis: .vertical)
                } footer: { Text("Link a metric for checks like \"Check ketones\"; its color shows on the task.") }
                if task != nil && unit == .none {
                    Section { Toggle("Done", isOn: $done) }
                }
                if let t = task {
                    AttachmentsSection(owner: t.uuid)
                    Section {
                        EditedByLabel(object: t)
                        Button("Delete", role: .destructive) {
                            if let t = task { ctx.delete(t); PersistenceController.shared.save(ctx) }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(task == nil ? "New task" : "Edit task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(title.isEmpty) }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let t = task else {
            category = presetCategory ?? ""
            if let d = presetDate { due = d }
            return
        }
        title = t.title ?? ""; category = t.category ?? ""; due = t.dueDate ?? Date(); allDay = t.isAllDay
        unit = t.recurrence.unit; interval = t.recurrence.interval; remind = Int(t.remindMinutesBefore)
        location = t.location ?? ""; notes = t.notes ?? ""; metric = t.metric; done = t.completedAt != nil
    }

    private func save() {
        let t = task ?? DataService.makeTask(title: title, due: due, for: profile, in: ctx)
        t.title = title; t.category = category.isEmpty ? nil : category; t.dueDate = due; t.isAllDay = allDay
        t.recurrence = Recurrence(unit: unit, interval: interval); t.remindMinutesBefore = Int32(remind)
        t.location = location.isEmpty ? nil : location; t.notes = notes.isEmpty ? nil : notes; t.metric = metric
        if unit == .none { t.completedAt = done ? (t.completedAt ?? Date()) : nil }
        PersistenceController.shared.save(ctx)
        dismiss()
    }
}
