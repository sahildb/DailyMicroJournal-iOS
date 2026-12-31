import Foundation
import Observation
import Photos

/// Holds the form. Nothing reaches the journal until `save`, and a form left unsaved when the app is
/// closed is gone.
@MainActor
@Observable
final class EditorModel {
    @ObservationIgnored let store: JournalStore
    private(set) var entryID: UUID?
    @ObservationIgnored private var storedDay: Day
    /// The date on the form. Like the rest of it, a change is stored only by `save`.
    var day: Day
    private(set) var stored: Draft
    var draft: Draft
    private(set) var editing: Bool
    /// The form was opened from the reading view, so leaving it goes back there.
    private(set) var openedFromReading = false
    /// What is typed in the "Add a tag" field.
    var tagText = ""

    private(set) var importing = 0
    /// The gallery is up. It stays until what was chosen is ready, so the form is not seen in between.
    private(set) var pickingGallery = false
    @ObservationIgnored private var galleryImport: Task<Void, Never>?
    /// Photos just added and still to be offered for cropping, the next one first.
    private(set) var toCrop: [String]
    /// How many were added together, those already dealt with included.
    private(set) var cropTotal: Int
    private(set) var cropping = false

    private(set) var dictation: Dictation?
    private(set) var transcribing = false

    @ObservationIgnored private var discarded = false
    /// Goes up when the form is left. What was still on its way into it is then dropped.
    @ObservationIgnored private var formsLeft = 0

    init(target: EditorTarget, store: JournalStore) {
        self.store = store
        let existing = store.entry(target.entryID)
        let base = existing?.draft ?? Draft()
        // A prompt's starting text counts as unchanged, so backing out of it asks nothing.
        let start = target.prompt?.apply(to: base, on: target.day) ?? base
        let date = existing?.day ?? target.day
        entryID = existing?.id
        day = date
        storedDay = date
        stored = start
        draft = start
        editing = existing == nil || target.startEditing
        toCrop = []
        cropTotal = 0
    }

    var dirty: Bool { draft != stored || day != storedDay || transcribing }
    /// True while something is still on its way into the form.
    var working: Bool { importing > 0 || transcribing }
    /// A feeling picked on Home is not a memory yet, so writing it up is still "new".
    var isNew: Bool { entryID == nil || stored.isMoodOnly }
    var canSave: Bool { !draft.title.isBlank && !working }

    func edit() {
        editing = true
        openedFromReading = true
    }

    /// Drops what was not saved and goes back to reading.
    func stopEditing() {
        formsLeft += 1
        cancelDictation()
        store.media.delete(Array(Set(draft.photos).subtracting(stored.photos)))
        draft = stored
        day = storedDay
        tagText = ""
        toCrop = []
        editing = false
    }

    /// Swaps the entry being read for another.
    func show(_ entry: Entry) {
        entryID = entry.id
        day = entry.day
        storedDay = entry.day
        stored = entry.draft
        draft = entry.draft
    }

    /// While reading, the heart is stored at once; in the form it waits for Save.
    func toggleFavorite() throws {
        var changed = draft
        changed.isFavorite.toggle()
        if editing {
            draft = changed
        } else if !changed.isEmpty {
            draft = changed
            try save()
        }
    }

    func addTag() {
        var name = tagText.trimmed
        if name.hasPrefix("#") { name.removeFirst() }
        name = name.lowercased()
        if !name.isEmpty && !draft.tags.contains(name) { draft.tags.append(name) }
        tagText = ""
    }

    func toggleTag(_ name: String) {
        if let index = draft.tags.firstIndex(of: name) {
            draft.tags.remove(at: index)
        } else {
            draft.tags.append(name)
        }
    }

    func save() throws {
        guard !draft.isEmpty, !working else { return }
        entryID = try store.save(draft, id: entryID, day: day)
        stored = draft
        storedDay = day
        editing = false
        toCrop = []
    }

    /// Throws away unsaved changes, including media added since the last save.
    func discard() {
        discarded = true
        cancelDictation()
        store.media.delete(Array(Set(draft.photos).subtracting(stored.photos)))
    }

    func delete() throws {
        let id = entryID
        if let id { try store.delete(id) }
        discard()
    }

    // MARK: - Media

    func openGallery() {
        cropTotal = 0
        pickingGallery = true
    }

    /// Also stops adding, if that has begun.
    func closeGallery() {
        galleryImport?.cancel()
        pickingGallery = false
    }

    /// Adds what was chosen, then closes the gallery. With photos among them the crop screen takes
    /// its place at once.
    func addFromGallery(_ assets: [PHAsset], onFailure: @escaping () -> Void) {
        let media = store.media
        galleryImport = Task {
            let added = await importMedia(pickerStaysUp: true) {
                var names: [String?] = []
                for asset in assets where !Task.isCancelled {
                    names.append(await MediaImport.store(asset, in: media))
                }
                return names
            }
            // A cancelled one must not close a gallery opened since.
            if !Task.isCancelled { pickingGallery = false }
            if !added { onFailure() }
        }
    }

    /// Adds what `work` imports to the form. False if some of it could not be added.
    func importMedia(pickerStaysUp: Bool = false,
                     _ work: @escaping @Sendable () async -> [String?]) async -> Bool {
        importing += 1
        defer { importing -= 1 }
        let form = formsLeft
        let results = await work()
        let names = results.compactMap { $0 }
        let photos = names.filter { !MediaStore.isVideo($0) }
        // Read in advance, so that the crop screen does not open without its picture.
        if pickerStaysUp, let first = photos.first {
            _ = await ImageLoader.image(store.media.url(first), maxPixel: 2048)
        }
        guard !discarded, form == formsLeft, !Task.isCancelled else {
            store.media.delete(names)
            return true
        }
        draft.photos += names
        if !photos.isEmpty {
            // Lets a picker or camera that is leaving finish, or the crop screen could not open.
            if !pickerStaysUp { try? await Task.sleep(for: .milliseconds(600)) }
            toCrop = photos
            cropTotal = photos.count
        }
        return names.count == results.count
    }

    func removeMedia(_ name: String) {
        draft.photos.removeAll { $0 == name }
        // Media already saved with the entry is deleted only when the removal is saved.
        if !stored.photos.contains(name) { store.media.delete([name]) }
    }

    /// Puts `part` of the photo, as fractions of it, in its place on the form. False if it failed.
    func crop(_ name: String, to part: CGRect) async -> Bool {
        guard !cropping else { return true }
        cropping = true
        defer { cropping = false }
        let media = store.media
        let cropped = await Task.detached { media.crop(name, to: part) }.value
        if let cropped {
            if discarded {
                media.delete([cropped])
            } else {
                draft.photos = draft.photos.map { $0 == name ? cropped : $0 }
                media.delete([name])
            }
        }
        keepWhole(name)
        return cropped != nil
    }

    func keepWhole(_ name: String) {
        toCrop.removeAll { $0 == name }
    }

    func stopCropping() {
        toCrop = []
    }

    // MARK: - Speaking

    func startDictation() throws {
        guard dictation == nil else { return }
        let next = Dictation()
        try next.start()
        dictation = next
    }

    /// Stops listening and adds what was said to the end of the text. False if nothing was heard,
    /// nil if nothing was listening.
    func keepDictation() async -> Bool? {
        guard let done = dictation else { return nil }
        dictation = nil
        transcribing = true
        let form = formsLeft
        let words = await done.finish()
        transcribing = false
        guard form == formsLeft else { return nil }
        draft.content = addWords(draft.content, words)
        return !words.isEmpty
    }

    func cancelDictation() {
        dictation?.cancel()
        dictation = nil
    }
}
