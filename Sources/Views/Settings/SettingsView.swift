import CoreData
import EventKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @ObservedObject var profile: Profile
    @Environment(\.managedObjectContext) private var ctx
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var calendar: CalendarSync
    @EnvironmentObject private var lock: AppLock
    @FetchRequest(sortDescriptors: [SortDescriptor(\Profile.createdAt)]) private var profiles: FetchedResults<Profile>

    @State private var settings = ProfileSettings()
    @State private var userName = DataService.deviceUserName
    @State private var photoItem: PhotosPickerItem?
    @State private var shareURL: URL?
    @State private var importingBackup = false
    @State private var importingTemplate = false
    @State private var message: String?
    @State private var notificationsAllowed: Bool?
    @State private var newProfile = false
    @State private var carePlan = false

    private var canEdit: Bool { PersistenceController.shared.canEdit(profile) }

    var body: some View {
        Form {
            profileSection
            SharingSection(profile: profile)
            thisPhoneSection
            wordsSection
            remindersSection
            calendarSection
            dataSection
            profilesSection
            aboutSection
        }
        .navigationTitle("Settings")
        .onAppear { settings = profile.settings }
        .onChange(of: settings) { _, new in
            guard canEdit, new != profile.settings else { return }
            profile.settings = new
            PersistenceController.shared.save(ctx)
        }
        .onChange(of: photoItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    profile.photo = img.resizedJPEG(maxSide: 600)
                    PersistenceController.shared.save(ctx)
                }
            }
        }
        .sheet(item: Binding(get: { shareURL.map(ShareFile.init) }, set: { shareURL = $0?.url })) { f in
            ShareSheet(items: [f.url])
        }
        .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                do {
                    let p = try BackupService.importBackup(from: url, into: ctx)
                    PersistenceController.shared.save(ctx)
                    message = "Restored as \"\(p.displayName)\". Switch to it under Profiles."
                } catch { message = "Couldn't read that backup: \(error.localizedDescription)" }
            }
        }
        .fileImporter(isPresented: $importingTemplate, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    let pack = try TemplatePack.decode(Data(contentsOf: url))
                    TemplateLibrary.apply(pack, to: profile, in: ctx)
                    PersistenceController.shared.save(ctx)
                    settings = profile.settings
                    message = "Added \"\(pack.name)\"."
                } catch { message = "That file isn't a CareLog template." }
            }
        }
        .alert("CareLog", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
        .sheet(isPresented: $newProfile) { NewProfileSheet() }
        .sheet(isPresented: $carePlan) { CarePlanSetupView(profile: profile) }
        .task { notificationsAllowed = await notificationStatus() }
    }

    // MARK: Sections

    private var profileSection: some View {
        Section {
            HStack(spacing: 14) {
                ProfilePhoto(profile: profile, size: 56)
                PhotosPicker(selection: $photoItem, matching: .images) { Text(profile.photo == nil ? "Add photo" : "Change photo") }
                if profile.photo != nil {
                    Spacer()
                    Button("Remove", role: .destructive) { profile.photo = nil; save() }.buttonStyle(.borderless)
                }
            }
            TextField("Name or nickname (optional)", text: Binding(get: { profile.name ?? "" },
                                                                 set: { profile.name = $0.isEmpty ? nil : $0 }), onCommit: save)
            Toggle("Include date of birth", isOn: Binding(get: { profile.birthDate != nil },
                                                          set: { profile.birthDate = $0 ? (profile.birthDate ?? Date()) : nil; save() }))
            if profile.birthDate != nil {
                DatePicker("Date of birth", selection: Binding(get: { profile.birthDate ?? Date() }, set: { profile.birthDate = $0; save() }),
                           in: ...Date(), displayedComponents: .date)
            }
            VStack(alignment: .leading) {
                Text("Important info (optional)").font(.caption).foregroundStyle(.secondary)
                TextField("Allergies, diagnoses, diet, emergency contacts…",
                          text: Binding(get: { profile.importantInfo ?? "" }, set: { profile.importantInfo = $0.isEmpty ? nil : $0 }),
                          axis: .vertical)
                    .lineLimit(3...10)
                    .onSubmit(save)
            }
            EditedByLabel(object: profile)
        } header: { Text("Profile") } footer: {
            Text("All optional. Whatever you fill in is encrypted in iCloud and printed on PDF reports; leave things blank for more privacy.")
        }
        .disabled(!canEdit)
        .onDisappear(perform: save)
    }

    private var thisPhoneSection: some View {
        Section {
            TextField("Your name", text: $userName)
                .onChange(of: userName) { _, v in DataService.deviceUserName = v.trimmingCharacters(in: .whitespaces) }
            if lock.isAvailable {
                Toggle("Lock with \(lock.biometryName)", isOn: Binding(get: { lock.isEnabled },
                                                                        set: { on in Task { await lock.setEnabled(on) } }))
            }
            Picker("Appearance", selection: $session.appearance) {
                ForEach(Appearance.allCases) { Text($0.displayName).tag($0) }
            }
            NavigationLink("Tabs") { TabsEditor(profile: profile) }
        } header: { Text("This phone") } footer: {
            Text("Your name is shown next to what you log. The lock, tabs and appearance only change this phone. With the lock on, the app also hides its contents in the app switcher.")
        }
    }

    private var wordsSection: some View {
        Section {
            HStack { Text("Items are called"); Spacer(); TextField("Item", text: $settings.itemSingular).multilineTextAlignment(.trailing) }
            HStack { Text("Plural"); Spacer(); TextField("Items", text: $settings.itemPlural).multilineTextAlignment(.trailing) }
            HStack { Text("Modes are called"); Spacer(); TextField("Modes", text: $settings.modesTitle).multilineTextAlignment(.trailing) }
            Button { carePlan = true } label: { Label("Care plan setup", systemImage: "list.clipboard") }
            Toggle("Dose check-off", isOn: $settings.doseTrackingEnabled)
            NavigationLink("Task categories") { StringListEditor(title: "Task categories", items: $settings.taskCategories) }
            NavigationLink("Home cards") { HomeCardsEditor(profile: profile, keys: $settings.homeMetricKeys) }
            Stepper("Upcoming shows \(settings.upcomingDays) days", value: $settings.upcomingDays, in: 1...60)
        } header: { Text("Care plan & layout") } footer: {
            Text("Care plan setup asks for the ranges and rules your care team gave you. Dose check-off lets you tick off each scheduled dose (turn it on per \(settings.itemSingular.lowercased())). Shared with everyone on this profile.")
        }
        .disabled(!canEdit)
    }

    private var remindersSection: some View {
        Section {
            if notificationsAllowed == false {
                Button("Allow notifications") {
                    Task {
                        notificationsAllowed = await ReminderScheduler.requestAuthorization()
                        if notificationsAllowed == false, let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
                    }
                }
            }
            Stepper("Refill reminder \(settings.defaultLeadTimeDays) days ahead", value: $settings.defaultLeadTimeDays, in: 0...30)
            Picker("Refill reminders at", selection: $settings.refillReminderHour) {
                ForEach(5..<22, id: \.self) { h in Text(hourLabel(h)).tag(h) }
            }
            Toggle("Quiet hours", isOn: Binding(get: { settings.quietHoursStart != nil },
                                                set: { settings.quietHoursStart = $0 ? 22 : nil; settings.quietHoursEnd = $0 ? 7 : nil }))
            if settings.quietHoursStart != nil {
                Picker("From", selection: Binding(get: { settings.quietHoursStart ?? 22 }, set: { settings.quietHoursStart = $0 })) {
                    ForEach(0..<24, id: \.self) { Text(hourLabel($0)).tag($0) }
                }
                Picker("Until", selection: Binding(get: { settings.quietHoursEnd ?? 7 }, set: { settings.quietHoursEnd = $0 })) {
                    ForEach(0..<24, id: \.self) { Text(hourLabel($0)).tag($0) }
                }
            }
        } header: { Text("Reminders") } footer: { Text("Check-in reminders skip quiet hours. Task reminders and refills always come through.") }
        .disabled(!canEdit)
    }

    private var calendarSection: some View {
        Section {
            if !calendar.authorized {
                Button("Connect to Calendar") { Task { _ = await calendar.requestAccess() } }
            } else {
                Picker("Add tasks to", selection: Binding(get: { calendar.pushCalendarID ?? "" },
                                                         set: { calendar.pushCalendarID = $0.isEmpty ? nil : $0; BackgroundRefresher.shared.refreshNow() })) {
                    Text("Don't add").tag("")
                    ForEach(calendar.writableCalendars, id: \.calendarIdentifier) { c in Text(c.title).tag(c.calendarIdentifier) }
                }
                NavigationLink("Show events from…") { CalendarPullPicker() }
            }
        } header: { Text("Calendar") } footer: {
            Text("Works with any calendar on this iPhone, including Google calendars added in iOS Settings. Several phones can add to the same shared calendar without duplicates.")
        }
    }

    private var dataSection: some View {
        Section {
            Button { export { try BackupService.exportSpreadsheet(profile) } } label: { Label("Export everything as a spreadsheet", systemImage: "tablecells") }
            Button { export { try BackupService.exportJSON(profile) } } label: { Label("Full backup (restorable)", systemImage: "externaldrive") }
            Button { export { try BackupService.exportCSV(profile) } } label: { Label("Entries as CSV", systemImage: "doc.plaintext") }
            Button { importingBackup = true } label: { Label("Restore a backup…", systemImage: "arrow.down.doc") }
            Menu {
                ForEach(TemplateLibrary.bundled()) { t in
                    Button(t.name) {
                        TemplateLibrary.apply(t, to: profile, in: ctx)
                        PersistenceController.shared.save(ctx)
                        settings = profile.settings
                        message = "Added \"\(t.name)\". Existing metrics were kept."
                    }
                }
                Button("From a file…") { importingTemplate = true }
            } label: { Label("Add a starter template", systemImage: "square.and.arrow.down.on.square") }
            Button {
                export {
                    let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(profile.displayName) setup template.json")
                    try enc.encode(TemplateLibrary.export(from: profile)).write(to: url)
                    return url
                }
            } label: { Label("Share my setup as a template", systemImage: "square.and.arrow.up.on.square") }
        } header: { Text("Your data") } footer: {
            Text("Save exports to Files, iCloud Drive or Google Drive. Restoring creates a separate profile and never overwrites.")
        }
    }

    private var profilesSection: some View {
        Section("Profiles") {
            ForEach(profiles, id: \.objectID) { p in
                Button {
                    session.currentProfileID = p.uuid?.uuidString
                } label: {
                    HStack {
                        ProfilePhoto(profile: p, size: 28)
                        Text(p.displayName).foregroundStyle(.primary)
                        if PersistenceController.shared.isParticipant(p) { Image(systemName: "person.2").foregroundStyle(.secondary) }
                        Spacer()
                        if p == profile { Image(systemName: "checkmark") }
                    }
                }
            }
            Button("New profile…") { newProfile = true }
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
            LabeledContent("iCloud", value: PersistenceController.shared.cloudKitContainerID ?? "Off")
            NavigationLink("Advanced") { AdvancedSettings() }
        } header: { Text("About") }
    }

    // MARK: Helpers

    private func save() { PersistenceController.shared.save(ctx) }

    private func export(_ make: () throws -> URL) {
        do { shareURL = try make() } catch { message = "Export failed: \(error.localizedDescription)" }
    }

    private func hourLabel(_ h: Int) -> String {
        let d = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }

    private func notificationStatus() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    private struct ShareFile: Identifiable { let url: URL; var id: String { url.absoluteString } }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct StringListEditor: View {
    let title: String
    @Binding var items: [String]
    @State private var newItem = ""
    var body: some View {
        List {
            ForEach(items, id: \.self) { Text($0) }
                .onDelete { items.remove(atOffsets: $0) }
                .onMove { items.move(fromOffsets: $0, toOffset: $1) }
            HStack {
                TextField("Add", text: $newItem).onSubmit(add)
                Button("Add", action: add).disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle(title)
        .toolbar { EditButton() }
    }
    private func add() {
        let v = newItem.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty, !items.contains(v) else { return }
        items.append(v); newItem = ""
    }
}

struct HomeCardsEditor: View {
    @ObservedObject var profile: Profile
    @Binding var keys: [String]
    var body: some View {
        List {
            Section("Shown on Home") {
                ForEach(keys, id: \.self) { k in Text(profile.metric(forKey: k)?.displayName ?? k) }
                    .onDelete { keys.remove(atOffsets: $0) }
                    .onMove { keys.move(fromOffsets: $0, toOffset: $1) }
            }
            Section("Add") {
                ForEach(profile.activeMetrics.filter { !keys.contains($0.key ?? "") }, id: \.objectID) { m in
                    Button { if let k = m.key { keys.append(k) } } label: { Label(m.displayName, systemImage: "plus") }
                }
            }
        }
        .navigationTitle("Home cards")
        .toolbar { EditButton() }
    }
}

struct CalendarPullPicker: View {
    @EnvironmentObject private var calendar: CalendarSync
    @EnvironmentObject private var lock: AppLock
    var body: some View {
        List {
            ForEach(calendar.allCalendars.filter { $0.calendarIdentifier != calendar.pushCalendarID }, id: \.calendarIdentifier) { c in
                Toggle(isOn: Binding(get: { calendar.pullCalendarIDs.contains(c.calendarIdentifier) },
                                     set: { on in
                                         var ids = calendar.pullCalendarIDs
                                         if on { ids.append(c.calendarIdentifier) } else { ids.removeAll { $0 == c.calendarIdentifier } }
                                         calendar.pullCalendarIDs = ids
                                     })) {
                    HStack {
                        Circle().fill(Color(cgColor: c.cgColor)).frame(width: 10, height: 10)
                        VStack(alignment: .leading) {
                            Text(c.title)
                            Text(c.source.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Show events from")
    }
}

struct NewProfileSheet: View {
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSession
    @State private var name = ""
    @State private var templateID: String?
    private let templates = TemplateLibrary.bundled()

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name or nickname (optional)", text: $name)
                Picker("Starting setup", selection: $templateID) {
                    Text("Blank").tag(String?.none)
                    ForEach(templates) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            .navigationTitle("New profile")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let p = DataService.makeProfile(name: name, in: ctx)
                        if name.trimmingCharacters(in: .whitespaces).isEmpty { p.name = nil }
                        if let t = templates.first(where: { $0.id == templateID }) { TemplateLibrary.apply(t, to: p, in: ctx) }
                        PersistenceController.shared.save(ctx)
                        session.currentProfileID = p.uuid?.uuidString
                        session.carePlanPromptProfileID = p.uuid?.uuidString
                        dismiss()
                    }
                }
            }
        }
    }
}

struct AdvancedSettings: View {
    @State private var result: String?
    var body: some View {
        Form {
            Section {
                Button("Rebuild reminders now") { BackgroundRefresher.shared.refreshNow(); result = "Done." }
            }
            Section {
                Button("Create iCloud schema") {
                    do { try PersistenceController.shared.initializeCloudKitSchema(); result = "Schema created. Deploy it to Production in the CloudKit Console." }
                    catch { result = "Failed: \(error.localizedDescription)" }
                }
            } footer: {
                Text("One-time setup step for the developer build (Development environment). See docs/SETUP.md.")
            }
            if let result { Section { Text(result) } }
        }
        .navigationTitle("Advanced")
    }
}

extension UIImage {
    func resizedJPEG(maxSide: CGFloat) -> Data? {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let img = UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
        return img.jpegData(compressionQuality: 0.8)
    }
}
