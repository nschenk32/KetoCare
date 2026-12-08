import CoreData
import PDFKit
import SwiftUI
import UIKit

/// Rounded card container used across screens.
struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }
}

/// SF Symbol name with a safe fallback.
struct SymbolImage: View {
    let name: String?
    var fallback = "circle"
    var body: some View {
        let n = (name?.isEmpty == false ? name! : fallback)
        Image(systemName: UIImage(systemName: n) != nil ? n : fallback)
    }
}

/// Shows a generated PDF and lets the person share/save/print it.
struct PDFPreviewSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PDFKitView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(url.deletingPathExtension().lastPathComponent)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
                }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url { uiView.document = PDFDocument(url: url) }
    }
}

/// Holds the report being previewed; the sheet is attached once at the root so report buttons
/// work from inside menus too.
@MainActor
final class ReportCenter: ObservableObject {
    static let shared = ReportCenter()
    struct Item: Identifiable { let url: URL; var id: String { url.absoluteString } }
    @Published var current: Item?

    func show(_ report: Report, fileName: String) {
        let data = PDFRenderer.render(report)
        if let url = PDFRenderer.writeTemporaryFile(data, name: fileName) { current = Item(url: url) }
    }
}

/// A button that builds a report on demand and previews it.
struct ReportButton: View {
    let label: String
    let fileName: String
    let build: @MainActor () -> Report

    var body: some View {
        Button {
            ReportCenter.shared.show(build(), fileName: fileName)
        } label: {
            Label(label, systemImage: "doc.richtext")
        }
    }
}

extension Date {
    var relativeShort: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: self, relativeTo: Date())
    }
}

/// Number text field bound to an optional NSNumber (used by editors).
struct NumberField: View {
    let title: String
    @Binding var value: NSNumber?
    var unit: String? = nil
    @State private var text = ""

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 120)
                .onChange(of: text) { _, new in value = ValueFormat.parse(new).map { NSNumber(value: $0) } }
            if let unit, !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
        }
        .onAppear { text = ValueFormat.plain(value?.doubleValue) }
        .onChange(of: value) { _, new in
            // Reflect values set from outside (e.g. when an editor loads existing data).
            if ValueFormat.parse(text) != new?.doubleValue { text = ValueFormat.plain(new?.doubleValue) }
        }
    }
}

/// "Edited by Mom · 2 hr ago" for any record that tracks edits.
struct EditedByLabel: View {
    @ObservedObject var object: NSManagedObject

    var body: some View {
        let at = object.value(forKey: "editedAt") as? Date
        let by = object.value(forKey: "editedBy") as? String
        if let at {
            Text("Last edited \(at.relativeShort)" + (by.map { " by \($0)" } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// Presents a sheet for a database object. (SwiftUI's `sheet(item:)` needs `Identifiable`, which
    /// Core Data objects don't reliably provide in every SDK, so this keys the sheet on non-nil instead.)
    func sheet<T: NSManagedObject, Content: View>(object: Binding<T?>,
                                                  @ViewBuilder content: @escaping (T) -> Content) -> some View {
        sheet(isPresented: Binding(get: { object.wrappedValue != nil },
                                   set: { if !$0 { object.wrappedValue = nil } })) {
            if let value = object.wrappedValue { content(value) }
        }
    }
}
