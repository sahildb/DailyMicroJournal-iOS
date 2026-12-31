import Foundation
import Observation

enum AppTab: Hashable {
    case home, calendar, insights, settings
}

/// What an editor screen was opened for. One screen serves both reading and writing.
struct EditorTarget: Hashable {
    var entryID: UUID?
    var day: Day
    var startEditing = false
    var prompt: Prompt?
}

enum Route: Hashable {
    case timeline, favorites, theme
    case editor(EditorTarget)
}

@MainActor
@Observable
final class Router {
    var tab = AppTab.home
    var path: [Route] = []

    /// Twice in a row, as from a double tap, opens a screen once.
    func push(_ route: Route) {
        if case .editor = route, case .editor = path.last { return }
        if path.last != route { path.append(route) }
    }

    func pop() {
        if !path.isEmpty { path.removeLast() }
    }

    /// An existing entry opens for reading.
    func open(_ entry: Entry) {
        push(.editor(EditorTarget(entryID: entry.id, day: entry.day)))
    }

    /// A new entry opens ready to type. A mood picked on the home screen becomes part of it instead
    /// of a second entry.
    func write(on day: Day, in store: JournalStore, prompt: Prompt? = nil) {
        push(.editor(EditorTarget(entryID: store.moodOnly(on: day)?.id, day: day, startEditing: true,
                                  prompt: prompt)))
    }
}

/// A short note at the foot of the screen that goes away by itself.
@MainActor
@Observable
final class Toaster {
    private(set) var message: String?
    @ObservationIgnored private var dismissal: Task<Void, Never>?

    func show(_ message: String) {
        self.message = message
        dismissal?.cancel()
        dismissal = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self.message = nil }
        }
    }

    /// Runs a change to the journal and says so if it could not be stored.
    func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            show("That could not be saved. Check that there is enough free space.")
        }
    }
}
