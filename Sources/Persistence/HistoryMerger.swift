import CoreData
import Foundation

/// Brings changes written by the widget extension (a separate process) into the app's view context,
/// using Core Data's persistent history. CloudKit imports already merge on their own.
enum HistoryMerger {
    static let widgetAuthor = "widget"
    private static let tokenKey = "historyToken.app"

    private static var lastToken: NSPersistentHistoryToken? {
        get {
            guard let data = UserDefaults.standard.data(forKey: tokenKey) else { return nil }
            return try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: data)
        }
        set {
            let data = newValue.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
            UserDefaults.standard.set(data, forKey: tokenKey)
        }
    }

    static func mergeExternalChanges(into persistence: PersistenceController) {
        let ctx = persistence.container.newBackgroundContext()
        ctx.performAndWait {
            let request = NSPersistentHistoryChangeRequest.fetchHistory(after: lastToken)
            if let fetch = NSPersistentHistoryTransaction.fetchRequest {
                fetch.predicate = NSPredicate(format: "author == %@", widgetAuthor)
                request.fetchRequest = fetch
            }
            guard let result = try? ctx.execute(request) as? NSPersistentHistoryResult,
                  let transactions = result.result as? [NSPersistentHistoryTransaction], !transactions.isEmpty else { return }
            let view = persistence.viewContext
            view.perform {
                for t in transactions { view.mergeChanges(fromContextDidSave: t.objectIDNotification()) }
            }
            lastToken = transactions.last?.token
        }
    }
}
