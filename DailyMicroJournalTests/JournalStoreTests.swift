import ImageIO
import SwiftData
import UniformTypeIdentifiers
import XCTest
@testable import DailyMicroJournal

@MainActor
final class JournalStoreTests: XCTestCase {
    private var folder: URL!
    private var media: MediaStore!

    override func setUp() async throws {
        folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        media = MediaStore(folder: folder.appending(path: "photos", directoryHint: .isDirectory))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func openStore() throws -> JournalStore {
        let configuration = ModelConfiguration(url: folder.appending(path: "journal.store"), cloudKitDatabase: .none)
        return try JournalStore(container: ModelContainer(for: EntryRecord.self, configurations: configuration),
                                media: media)
    }

    private func file(_ name: String) throws -> String {
        try Data([1]).write(to: media.url(name))
        return name
    }

    private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: media.url(name).path) }

    private let day = Day(epoch: 20_000)

    func testEntriesAreStillThereWhenTheJournalIsOpenedAgain() throws {
        let draft = Draft(title: "A walk", content: "By the river", mood: 4, isFavorite: true,
                          tags: ["b", "a"], photos: ["2.jpg", "1.mp4"])
        let id = try XCTUnwrap(openStore().save(draft, id: nil, day: day))

        let reopened = try openStore()

        XCTAssertEqual(reopened.entry(id)?.draft, draft)
        XCTAssertEqual(reopened.entry(id)?.day, day)
    }

    func testEmptyingAnEntryRemovesItAndItsFiles() throws {
        let store = try openStore()
        let photo = try file("a.jpg")
        let id = try XCTUnwrap(store.save(Draft(title: "t", photos: [photo]), id: nil, day: day))

        XCTAssertNil(try store.save(Draft(), id: id, day: day))

        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(exists(photo))
    }

    func testDeletingRemovesTheFiles() throws {
        let store = try openStore()
        let photo = try file("a.jpg")
        let id = try XCTUnwrap(store.save(Draft(photos: [photo]), id: nil, day: day))

        try store.delete(id)

        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(exists(photo))
    }

    func testAMoodPickedOnHomeIsNotAMomentAndIsWrittenInto() throws {
        let store = try openStore()
        try store.setMood(.good, on: day)
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertTrue(store.moments.isEmpty)
        let id = try XCTUnwrap(store.moodOnly(on: day)?.id)

        try store.save(Draft(title: "Now a memory", mood: 4), id: id, day: day)

        XCTAssertEqual(store.entries.count, 1)
        XCTAssertEqual(store.moments.map(\.id), [id])
    }

    func testPickingTheSameMoodAgainClearsIt() throws {
        let store = try openStore()
        try store.setMood(.good, on: day)
        try store.setMood(.bad, on: day)
        XCTAssertEqual(store.entries.map(\.mood), [.bad])
        try store.setMood(.bad, on: day)
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testAHeartNeverDeletesAnEntry() throws {
        let store = try openStore()
        let id = try XCTUnwrap(store.save(Draft(isFavorite: true), id: nil, day: day))

        try store.toggleFavorite(id)

        XCTAssertEqual(store.entry(id)?.isFavorite, true)
    }

    func testRestoreAddsAndUpdates() throws {
        let store = try openStore()
        let old = try file("old.jpg")
        let id = try XCTUnwrap(store.save(Draft(title: "phone", photos: [old]), id: nil, day: day))
        let onPhone = try XCTUnwrap(store.entry(id))

        let restored = try store.restore([
            SavedEntry(day: day, createdAt: onPhone.createdAt, updatedAt: onPhone.updatedAt + 1,
                       draft: Draft(title: "backup")),
            SavedEntry(day: day - 1, createdAt: 1, updatedAt: 1, draft: Draft(mood: 2)),
        ], missing: 0)

        XCTAssertEqual(restored, Restored(memories: 0, entries: 1, replaced: 1, missing: 0))
        XCTAssertEqual(store.entry(id)?.title, "backup")
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertFalse(exists(old))
    }

    func testEveryUnusedFileIsCleanedUp() throws {
        let store = try openStore()
        let used = try file("used.jpg")
        let unsaved = try file("unsaved.jpg")
        try store.save(Draft(photos: [used]), id: nil, day: day)

        store.removeOrphans()

        XCTAssertEqual([used, unsaved].map(exists), [true, false])
    }

    // MARK: - PIN and settings

    func testOnlyTheRightPinMatches() {
        let stored = Pin.hash("2468")
        XCTAssertTrue(Pin.matches("2468", stored: stored))
        XCTAssertFalse(Pin.matches("2469", stored: stored))
        XCTAssertFalse(Pin.matches("2468", stored: "nonsense"))
        XCTAssertNotEqual(Pin.hash("2468"), stored, "salted")
        XCTAssertFalse(stored.contains("2468"))
    }

    func testSettingsAreKeptAndRemovingThePinTurnsOffFaceID() async throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.reminderMinutes, 21 * 60)
        XCTAssertTrue(settings.prompts)

        await settings.setPin("123456")
        settings.biometric = true
        settings.color = .lavender

        let reread = AppSettings(defaults: defaults)
        XCTAssertTrue(reread.isLocked)
        XCTAssertEqual(reread.pinLength, 6)
        XCTAssertEqual(reread.color, .lavender)

        reread.removePin()
        XCTAssertFalse(AppSettings(defaults: defaults).isLocked)
        XCTAssertFalse(AppSettings(defaults: defaults).biometric)
    }

    // MARK: - Media and PDF

    /// A plain picture of the given size, as a PNG file would hold it.
    private func png(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.5, green: 0.7, blue: 0.4, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func size(_ name: String) throws -> CGSize {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(media.url(name) as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return CGSize(width: image.width, height: image.height)
    }

    func testAPhotoIsStoredAsASmallerJpegAndCanBeCropped() throws {
        let name = try XCTUnwrap(media.importPhoto(data: png(width: 4000, height: 2000)))
        XCTAssertTrue(name.hasSuffix(".jpg"))
        XCTAssertFalse(MediaStore.isVideo(name))
        XCTAssertEqual(try size(name), CGSize(width: 2048, height: 1024))

        let cut = try XCTUnwrap(media.crop(name, to: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)))

        XCTAssertNotEqual(cut, name)
        XCTAssertEqual(try size(cut), CGSize(width: 1024, height: 512))
        XCTAssertNil(media.importPhoto(data: Data("not a picture".utf8)))
    }

    func testAStoredPhotoNoLongerSaysWhereItWasTaken() throws {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png(width: 40, height: 30) as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let tagged = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(tagged, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 18.52, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 73.86, kCGImagePropertyGPSLongitudeRef: "E",
        ]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        func location(_ source: CGImageSource?) -> Any? {
            let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as NSDictionary? }
            return properties?[kCGImagePropertyGPSDictionary]
        }
        XCTAssertNotNil(location(CGImageSourceCreateWithData(tagged, nil)), "the sample has a location")

        let name = try XCTUnwrap(media.importPhoto(data: tagged as Data))

        XCTAssertNil(location(CGImageSourceCreateWithURL(media.url(name) as CFURL, nil)))
    }

    /// Journal data stays on the phone.
    func testTheJournalFolderIsLeftOutOfBackups() throws {
        var folder = JournalFolder.url
        folder.removeAllCachedResourceValues()
        XCTAssertEqual(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    func testThePdfHoldsEveryMemory() throws {
        let photo = try XCTUnwrap(media.importPhoto(data: png(width: 800, height: 600)))
        let long = String(repeating: "A long day by the river. ", count: 600)
        let memories = [
            SavedEntry(day: day, createdAt: 1, updatedAt: 1,
                       draft: Draft(title: "A walk", content: long, mood: 4, tags: ["park"], photos: [photo, "gone.mp4"])),
            SavedEntry(day: day + 1, createdAt: 2, updatedAt: 2, draft: Draft(title: "Tea")),
        ]
        let url = folder.appending(path: "journal.pdf")

        try PDFExport.write(memories, to: url, media: media.url)

        let document = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertGreaterThan(document.numberOfPages, 1)
        if let keep = ProcessInfo.processInfo.environment["KEEP_PDF"] {
            try? FileManager.default.copyItem(at: url, to: URL(filePath: keep))
        }
    }
}
