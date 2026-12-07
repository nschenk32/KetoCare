import SwiftUI

/// Choose, order, rename and re-icon the bottom tabs on this phone.
struct TabsEditor: View {
    @ObservedObject var profile: Profile
    @EnvironmentObject private var session: AppSession
    @Environment(\.managedObjectContext) private var ctx
    @State private var tabs: [TabPage] = []
    @State private var editing: TabPage?
    @State private var adding = false

    var body: some View {
        List {
            Section {
                ForEach(tabs) { tab in
                    Button { editing = tab } label: {
                        HStack {
                            SymbolImage(name: tab.icon).frame(width: 28)
                            VStack(alignment: .leading) {
                                Text(tab.title).foregroundStyle(.primary)
                                Text(describe(tab)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .deleteDisabled(tab.kind == .settings)
                }
                .onMove { tabs.move(fromOffsets: $0, toOffset: $1); persist() }
                .onDelete { tabs.remove(atOffsets: $0); persist() }
                Button { adding = true } label: { Label("Add a tab", systemImage: "plus") }
            } footer: {
                Text("The first four show in the tab bar; the rest go under More. Settings can't be removed. This only changes this phone.")
            }
            Section {
                Button("Use this layout as the default for others") {
                    var s = profile.settings
                    s.defaultTabs = tabs
                    profile.settings = s
                    PersistenceController.shared.save(ctx)
                }
                .disabled(!PersistenceController.shared.canEdit(profile))
                Button("Reset to default", role: .destructive) {
                    session.resetTabs(for: profile)
                    tabs = session.tabs(for: profile)
                }
            } footer: { Text("Others who haven't customized their tabs will get this layout.") }
        }
        .navigationTitle("Tabs")
        .toolbar { EditButton() }
        .onAppear { tabs = session.tabs(for: profile) }
        .sheet(item: $editing) { tab in
            TabPageEditor(profile: profile, page: tab) { updated in
                if let i = tabs.firstIndex(where: { $0.id == updated.id }) { tabs[i] = updated; persist() }
            }
        }
        .sheet(isPresented: $adding) {
            TabPageEditor(profile: profile, page: nil) { new in tabs.insert(new, at: max(0, tabs.count - 1)); persist() }
        }
    }

    private func persist() { session.saveTabs(tabs, for: profile) }

    private func describe(_ t: TabPage) -> String {
        if let p = t.parameter, !p.isEmpty {
            if t.kind == .metric { return "\(t.kind.displayName): \(profile.metric(forKey: p)?.displayName ?? p)" }
            return "\(t.kind.displayName): \(p)"
        }
        return t.kind.displayName
    }
}

struct TabPageEditor: View {
    @ObservedObject var profile: Profile
    let page: TabPage?
    let onSave: (TabPage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: TabPage.Kind = .home
    @State private var parameter = ""
    @State private var title = ""
    @State private var icon = ""
    @State private var loaded = false

    private let suggestedIcons = ["house", "chart.xyaxis.line", "drop", "pills", "cross.case", "calendar", "checklist",
                                  "thermometer.medium", "heart.text.square", "lungs", "fork.knife", "waterbottle",
                                  "bed.double", "brain.head.profile", "list.clipboard", "clock.arrow.circlepath", "gearshape"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Page", selection: $kind) {
                        ForEach(TabPage.Kind.allCases.filter { $0 != .settings || page?.kind == .settings }) { Text($0.displayName).tag($0) }
                    }
                    .disabled(page?.kind == .settings)
                    switch kind {
                    case .metricGroup:
                        Picker("Group", selection: $parameter) { ForEach(profile.metricGroups, id: \.self) { Text($0).tag($0) } }
                    case .metric:
                        Picker("Metric", selection: $parameter) {
                            ForEach(profile.activeMetrics, id: \.objectID) { m in Text(m.displayName).tag(m.key ?? "") }
                        }
                    case .itemCategory:
                        Picker("Category", selection: $parameter) { ForEach(profile.itemCategories, id: \.self) { Text($0).tag($0) } }
                    case .growth:
                        Picker("Group", selection: $parameter) {
                            Text("Growth").tag("")
                            ForEach(profile.metricGroups.filter { $0 != "Growth" }, id: \.self) { Text($0).tag($0) }
                        }
                    case .tasks:
                        Picker("Show", selection: $parameter) {
                            Text("All").tag("")
                            ForEach(profile.settings.taskCategories, id: \.self) { Text($0).tag($0) }
                        }
                    default:
                        EmptyView()
                    }
                }
                Section("Label") {
                    TextField("Title", text: $title)
                    HStack {
                        TextField("SF Symbol", text: $icon).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SymbolImage(name: icon)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(suggestedIcons, id: \.self) { s in
                                Button { icon = s } label: { Image(systemName: s).font(.title3).frame(width: 36, height: 36) }
                                    .buttonStyle(.bordered).tint(icon == s ? .accentColor : .secondary)
                                    .accessibilityLabel(s)
                            }
                        }
                    }
                }
            }
            .navigationTitle(page == nil ? "Add tab" : "Edit tab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var p = page ?? TabPage(kind: kind)
                        p.kind = kind
                        p.parameter = parameter.isEmpty ? nil : parameter
                        p.title = title.isEmpty ? defaultTitle : title
                        p.icon = icon.isEmpty ? kind.defaultIcon : icon
                        onSave(p)
                        dismiss()
                    }
                    .disabled(kind.needsParameter && parameter.isEmpty)
                }
            }
            .onAppear {
                if let p = page { kind = p.kind; parameter = p.parameter ?? ""; title = p.title; icon = p.icon }
                DispatchQueue.main.async { loaded = true }
            }
            .onChange(of: kind) { old, new in
                guard loaded else { return }
                parameter = ""
                title = ""
                if icon.isEmpty || icon == old.defaultIcon { icon = new.defaultIcon }
            }
        }
    }

    private var defaultTitle: String {
        switch kind {
        case .metric: return profile.metric(forKey: parameter)?.displayName ?? "Metric"
        case .metricGroup, .itemCategory: return parameter
        case .tasks: return parameter.isEmpty ? "Tasks" : parameter
        case .items: return profile.settings.itemPlural
        case .modes: return profile.settings.modesTitle
        default: return kind.displayName
        }
    }
}
