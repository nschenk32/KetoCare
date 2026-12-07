import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Photos and files attached to a record. They stay on this phone only.
struct AttachmentsSection: View {
    let owner: UUID?
    @State private var items: [AttachmentStore.Attachment] = []
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var preview: URL?
    @State private var error: String?

    var body: some View {
        Section {
            if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(items) { a in
                            Button { preview = a.url } label: { thumbnail(a) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    ShareLink(item: a.url)
                                    Button("Delete", role: .destructive) { AttachmentStore.delete(a); reload() }
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            HStack {
                PhotosPicker(selection: $photo, matching: .images) { Label("Photo", systemImage: "photo") }
                Spacer()
                Button { importing = true } label: { Label("File", systemImage: "doc") }
            }
            .buttonStyle(.borderless)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        } header: { Text("Attachments") } footer: {
            Text("Only on this phone. Not synced or shared, and not in iCloud backups. Long-press one to share or delete it.")
        }
        .onAppear(perform: reload)
        .onChange(of: photo) { _, item in
            guard let owner, let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) ?? data
                    do { try AttachmentStore.add(data: jpeg, fileExtension: "jpg", owner: owner) } catch { self.error = error.localizedDescription }
                    reload()
                }
                photo = nil
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image, .data]) { result in
            guard let owner, case .success(let url) = result else { return }
            do { try AttachmentStore.addFile(at: url, owner: owner) } catch { self.error = error.localizedDescription }
            reload()
        }
        .sheet(item: Binding(get: { preview.map(PreviewItem.init) }, set: { preview = $0?.url })) { p in
            QuickLookView(url: p.url).ignoresSafeArea()
        }
    }

    private func reload() { items = AttachmentStore.list(for: owner) }

    @ViewBuilder private func thumbnail(_ a: AttachmentStore.Attachment) -> some View {
        Group {
            if a.isImage, let img = UIImage(contentsOfFile: a.url.path) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "doc.text").font(.title2)
                    Text(a.url.pathExtension.uppercased()).font(.caption2)
                }
                .foregroundStyle(.secondary)
            }
        }
        .frame(width: 72, height: 72)
        .background(Color(.tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel(a.name)
    }

    private struct PreviewItem: Identifiable { let url: URL; var id: String { url.path } }
}

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UINavigationController {
        let ql = QLPreviewController()
        ql.dataSource = context.coordinator
        return UINavigationController(rootViewController: ql)
    }
    func updateUIViewController(_ vc: UINavigationController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
