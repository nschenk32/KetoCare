import CloudKit
import SwiftUI
import UIKit

/// Presents Apple's standard sharing sheet (invite by Messages/Mail/link, manage people, stop sharing).
@MainActor
enum CloudSharingPresenter {
    private static var delegate: SharingDelegate?

    static func present(share: CKShare, profile: Profile) {
        guard let container = PersistenceController.shared.ckContainer,
              let root = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController
        else { return }
        let controller = UICloudSharingController(share: share, container: container)
        let d = SharingDelegate(title: "Care profile", thumbnail: nil)  // generic: share metadata isn't end-to-end encrypted
        delegate = d
        controller.delegate = d
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        controller.modalPresentationStyle = .formSheet
        var top = root
        while let presented = top.presentedViewController { top = presented }
        top.present(controller, animated: true)
    }

    final class SharingDelegate: NSObject, UICloudSharingControllerDelegate {
        let title: String
        let thumbnail: Data?
        init(title: String, thumbnail: Data?) { self.title = title; self.thumbnail = thumbnail }

        func itemTitle(for csc: UICloudSharingController) -> String? { title }
        func itemThumbnailData(for csc: UICloudSharingController) -> Data? { thumbnail }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            print("CareLog: share save failed: \(error)")
        }

        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
            if let share = csc.share { PersistenceController.shared.persistUpdatedShare(share) }
        }

        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            // Owner stopped sharing: nothing to purge locally. A participant leaving: remove the copy.
            if let share = csc.share, share.currentUserParticipant?.role != .owner {
                PersistenceController.shared.purgeSharedZone(of: share)
            }
        }
    }
}

struct SharingSection: View {
    @ObservedObject var profile: Profile
    @State private var working = false
    @State private var error: String?

    private var persistence: PersistenceController { .shared }

    var body: some View {
        Section {
            if persistence.cloudKitContainerID == nil {
                Text("iCloud sync isn't set up in this build.").foregroundStyle(.secondary)
            } else {
                let share = persistence.existingShare(for: profile)
                if persistence.isParticipant(profile) {
                    Label("Shared with you by \(ownerName(share))", systemImage: "person.2.fill")
                } else if let share {
                    Label("Shared with \(share.participants.filter { $0.role != .owner }.count) \(share.participants.count == 2 ? "person" : "people")",
                          systemImage: "person.2.fill")
                } else {
                    Text("Invite family so you both see and log the same data in real time.").font(.callout)
                }
                Button {
                    Task { await openSharing() }
                } label: {
                    HStack {
                        Label(share == nil ? "Share \(profile.displayName)…" : "Manage sharing…", systemImage: "person.crop.circle.badge.plus")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(working)
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }
        } header: { Text("Sharing") } footer: {
            Text("Uses iCloud. The person you invite opens the link on their iPhone with this app installed.")
        }
    }

    private func ownerName(_ share: CKShare?) -> String {
        guard let c = share?.owner.userIdentity.nameComponents else { return "someone" }
        return PersonNameComponentsFormatter.localizedString(from: c, style: .default)
    }

    private func openSharing() async {
        working = true
        defer { working = false }
        do {
            let share = try await persistence.share(profile)
            CloudSharingPresenter.present(share: share, profile: profile)
        } catch {
            self.error = "Couldn't start sharing: \(error.localizedDescription). Check that you're signed in to iCloud."
        }
    }
}
