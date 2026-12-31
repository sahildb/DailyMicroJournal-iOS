import SwiftData
import SwiftUI
import UserNotifications

/// Where the journal lives. Journal data stays on the phone: the folder is left out of iCloud and
/// computer backups.
enum JournalFolder {
    static let url: URL = {
        var url = URL.applicationSupportDirectory.appending(path: "Journal", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()
}

/// The objects the whole app shares.
@MainActor
struct AppModel {
    let store: JournalStore
    let settings = AppSettings()
    let router = Router()
    let toaster = Toaster()
    let files = FileTasks()

    static func open() throws -> AppModel {
        let configuration = ModelConfiguration(url: JournalFolder.url.appending(path: "journal.store"),
                                               cloudKitDatabase: .none)
        let container = try ModelContainer(for: EntryRecord.self, configurations: configuration)
        let media = MediaStore(folder: JournalFolder.url.appending(path: "photos", directoryHint: .isDirectory))
        let app = AppModel(store: try JournalStore(container: container, media: media))

        app.store.didChange = { [store = app.store, settings = app.settings] in
            refreshReminder(store: store, settings: settings)
        }
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        // A memory left unsaved when the app was closed is not brought back. Its media goes here, and
        // the text that earlier builds wrote aside.
        app.store.removeOrphans()
        try? FileManager.default.removeItem(at: JournalFolder.url.appending(path: "unsaved.json"))
        return app
    }

    static func refreshReminder(store: JournalStore, settings: AppSettings) {
        Reminder.refresh(on: settings.reminderOn, minutes: settings.reminderMinutes,
                         momentDays: Set(store.moments.map(\.day)))
    }
}

@main
struct DailyMicroJournalApp: App {
    @State private var app = Result { try AppModel.open() }

    init() {
        Appearance.setUpBars()
    }

    var body: some Scene {
        WindowGroup {
            switch app {
            case .success(let app):
                RootView()
                    .environment(app.store)
                    .environment(app.settings)
                    .environment(app.router)
                    .environment(app.toaster)
                    .environment(app.files)
            case .failure:
                // The store is left as it is: it is the only copy of the journal.
                ContentUnavailableView(
                    "Moment can't open your journal",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Your entries have not been changed. Free up some space, or update the app, and open it again."))
            }
        }
    }
}
