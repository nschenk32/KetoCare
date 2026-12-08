import CoreData
import SwiftUI
import UIKit

/// Modes are temporary states (e.g. "Sick mode") with their own quick-log buttons and
/// more frequent reminders. All of it is defined as data in the mode editor.
struct ModesView: View {
    @ObservedObject var profile: Profile
    let title: String
    @Environment(\.managedObjectContext) private var ctx
    @FetchRequest private var modes: FetchedResults<ModeDefinition>
    @FetchRequest private var sessions: FetchedResults<ModeSession>
    @FetchRequest private var todaysEntries: FetchedResults<LogEntry>
    @State private var editingMode: ModeDefinition?
    @State private var creating = false
    @State private var logging: MetricDefinition?
    @State private var undoEntry: LogEntry?

    init(profile: Profile, title: String) {
        self.profile = profile
        self.title = title
        _modes = FetchRequest(sortDescriptors: [SortDescriptor(\.sortOrder)], predicate: NSPredicate(format: "profile == %@", profile))
        _sessions = FetchRequest(sortDescriptors: [SortDescriptor(\.startedAt, order: .reverse)], predicate: NSPredicate(format: "profile == %@", profile))
        let start = Calendar.current.startOfDay(for: Date())
        _todaysEntries = FetchRequest(sortDescriptors: [SortDescriptor(\.timestamp)],
                                      predicate: NSPredicate(format: "profile == %@ AND timestamp >= %@", profile, start as NSDate))
    }

    private var active: ModeSession? { sessions.first { $0.endedAt == nil } }

    var body: some View {
        List {
            if let session = active, let mode = session.mode {
                activeSection(session, mode)
            }
            Section(active == nil ? "Start" : "Switch") {
                if modes.isEmpty { Text("No modes yet. Create one with +.").foregroundStyle(.secondary) }
                ForEach(modes, id: \.objectID) { mode in
                    HStack {
                        SymbolImage(name: mode.iconName, fallback: "flag").foregroundStyle(HexColor.color(mode.colorHex) ?? .orange)
                        Text(mode.displayName)
                        Spacer()
                        if active?.mode != mode {
                            Button("Start") { DataService.start(mode, in: ctx); PersistenceController.shared.save(ctx) }
                                .buttonStyle(.borderedProminent).tint(HexColor.color(mode.colorHex) ?? .orange)
                        }
                        Button { editingMode = mode } label: { Image(systemName: "slider.horizontal.3") }
                            .buttonStyle(.borderless).accessibilityLabel("Edit \(mode.displayName)")
                    }
                }
            }
            let past = sessions.filter { $0.endedAt != nil }
            if !past.isEmpty {
                Section("Past") {
                    ForEach(past.prefix(30), id: \.objectID) { s in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(s.mode?.displayName ?? "Mode")
                                Text("\(s.startedAt?.formatted(date: .abbreviated, time: .omitted) ?? "") – \(s.endedAt?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ReportButton(label: "PDF", fileName: "\(s.mode?.displayName ?? "Mode") summary – \(profile.displayName)") {
                                ReportBuilder.session(s, profile: profile)
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    .onDelete { idx in
                        let list = Array(past.prefix(30))
                        idx.map { list[$0] }.forEach(ctx.delete)
                        PersistenceController.shared.save(ctx)
                    }
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { creating = true } label: { Image(systemName: "plus") } }
        }
        .sheet(object: $editingMode) { m in ModeEditor(profile: profile, mode: m) }
        .sheet(isPresented: $creating) { ModeEditor(profile: profile, mode: nil) }
        .sheet(object: $logging) { m in LogEntrySheet(metric: m) }
        .safeAreaInset(edge: .bottom) {
            if let e = undoEntry {
                HStack {
                    Text("Logged \(e.metric?.displayName ?? "")")
                    Spacer()
                    Button("Undo") { ctx.delete(e); PersistenceController.shared.save(ctx); undoEntry = nil }
                }
                .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal)
                .task(id: e.objectID) { try? await Task.sleep(nanoseconds: 4_000_000_000); undoEntry = nil }
            }
        }
    }

    @ViewBuilder
    private func activeSection(_ session: ModeSession, _ mode: ModeDefinition) -> some View {
        let tint = HexColor.color(mode.colorHex) ?? .orange
        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    SymbolImage(name: mode.iconName, fallback: "flag")
                    Text("\(mode.displayName) on").font(.title3.weight(.bold))
                    Spacer()
                    Button("End") { DataService.end(session); PersistenceController.shared.save(ctx) }
                        .buttonStyle(.bordered)
                }
                Text(subtitle(session, mode)).font(.caption)
            }
            .foregroundStyle(tint)

            let metrics = mode.quickLogMetrics
            if !metrics.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(metrics, id: \.objectID) { m in
                        Button { quickLog(m) } label: {
                            VStack(spacing: 4) {
                                SymbolImage(name: m.iconName, fallback: "plus.circle").font(.title3)
                                Text(m.displayName).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                        }
                        .buttonStyle(.bordered)
                        .tint(HexColor.color(m.colorHex) ?? tint)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: { Text("Now") }

        let rules = mode.allRules.compactMap(\.metric)
        if !rules.isEmpty {
            Section("Today") {
                ForEach(rules, id: \.objectID) { m in
                    HStack {
                        Text(m.displayName)
                        Spacer()
                        let today = m.aggregate(on: Date())
                        Text(m.format(today)).font(.body.monospacedDigit().weight(.semibold))
                            .foregroundStyle(m.isOutOfAlertRange(today) ? Color.red : Color.primary)
                        if let goal = m.dailyGoal?.doubleValue { Text("/ \(m.format(goal, withUnit: false))").foregroundStyle(.secondary) }
                    }
                }
            }
        }
        if let notes = mode.notes, !notes.isEmpty {
            Section("Plan") { Text(notes) }
        }
        Section {
            ReportButton(label: "Share summary PDF", fileName: "\(mode.displayName) summary – \(profile.displayName)") {
                ReportBuilder.session(session, profile: profile)
            }
        }
    }

    private func subtitle(_ s: ModeSession, _ m: ModeDefinition) -> String {
        var parts: [String] = []
        if let start = s.startedAt {
            let days = (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: start), to: Date()).day ?? 0) + 1
            parts.append("Day \(days) · since \(start.formatted(date: .abbreviated, time: .shortened))")
        }
        if m.checkInIntervalMinutes > 0 {
            let mins = Int(m.checkInIntervalMinutes)
            parts.append("check-ins every \(mins % 60 == 0 ? "\(mins / 60) hr" : "\(mins) min")")
        }
        return parts.joined(separator: " · ")
    }

    private func quickLog(_ m: MetricDefinition) {
        if m.kind == .count {
            undoEntry = DataService.log(m, value: 1, in: ctx)
            PersistenceController.shared.save(ctx)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            logging = m
        }
    }
}

struct ModeEditor: View {
    @ObservedObject var profile: Profile
    let mode: ModeDefinition?
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    struct RuleDraft: Identifiable { let id = UUID(); var metric: MetricDefinition; var interval: Int; var quickLog: Bool }

    @State private var name = ""
    @State private var icon = ""
    @State private var colorHex: String?
    @State private var checkIn = 0
    @State private var message = ""
    @State private var notes = ""
    @State private var rules: [RuleDraft] = []
    @State private var confirmDelete = false

    private let intervals = [0, 30, 60, 120, 180, 240, 360, 480]
    private func label(_ m: Int) -> String { m == 0 ? "Off" : m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m) min" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (e.g. Sick mode)", text: $name)
                    HStack {
                        TextField("SF Symbol (e.g. thermometer.medium)", text: $icon).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SymbolImage(name: icon, fallback: "flag").foregroundStyle(HexColor.color(colorHex) ?? .orange)
                    }
                    HexColorPicker(title: "Color", hex: $colorHex)
                }
                Section("General check-in") {
                    Picker("Every", selection: $checkIn) { ForEach(intervals, id: \.self) { Text(label($0)).tag($0) } }
                    TextField("Message", text: $message)
                }
                Section {
                    ForEach($rules) { $r in
                        VStack(alignment: .leading) {
                            Text(r.metric.displayName).font(.body.weight(.medium))
                            Toggle("Quick-log button", isOn: $r.quickLog)
                            Picker("Remind every", selection: $r.interval) { ForEach(intervals, id: \.self) { Text(label($0)).tag($0) } }
                        }
                    }
                    .onDelete { rules.remove(atOffsets: $0) }
                    .onMove { rules.move(fromOffsets: $0, toOffset: $1) }
                    Menu {
                        ForEach(profile.activeMetrics.filter { m in !m.isFormula && !rules.contains { $0.metric == m } }, id: \.objectID) { m in
                            Button(m.displayName) { rules.append(RuleDraft(metric: m, interval: 0, quickLog: true)) }
                        }
                    } label: { Label("Add metric", systemImage: "plus") }
                } header: { Text("What to track in this mode") } footer: {
                    Text("Reminders count from the last time that metric was logged and skip quiet hours.")
                }
                Section {
                    TextField("e.g. when to call the team (set with your care team)", text: $notes, axis: .vertical).lineLimit(3...10)
                } header: { Text("Plan / notes") }
                if let m = mode {
                    Section {
                        EditedByLabel(object: m)
                        Button("Delete mode", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(mode == nil ? "New mode" : "Edit mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(name.isEmpty) }
            }
            .confirmationDialog("Delete \(name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let m = mode { ctx.delete(m); PersistenceController.shared.save(ctx) }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let m = mode else { return }
        name = m.name ?? ""; icon = m.iconName ?? ""; colorHex = m.colorHex
        checkIn = Int(m.checkInIntervalMinutes); message = m.checkInMessage ?? ""; notes = m.notes ?? ""
        rules = m.allRules.compactMap { r in r.metric.map { RuleDraft(metric: $0, interval: Int(r.intervalMinutes), quickLog: r.showInQuickLog) } }
    }

    private func save() {
        let m = mode ?? DataService.makeMode(name: name, for: profile, in: ctx)
        m.name = name; m.iconName = icon.isEmpty ? nil : icon; m.colorHex = colorHex
        m.checkInIntervalMinutes = Int32(checkIn); m.checkInMessage = message.isEmpty ? nil : message; m.notes = notes.isEmpty ? nil : notes
        for old in m.allRules { ctx.delete(old) }
        for (i, r) in rules.enumerated() {
            let rule = DataService.make(ModeMetricRule.self, for: profile, in: ctx)
            rule.mode = m; rule.metric = r.metric; rule.intervalMinutes = Int32(r.interval); rule.showInQuickLog = r.quickLog; rule.sortOrder = Int32(i)
        }
        PersistenceController.shared.save(ctx)
        dismiss()
    }
}
