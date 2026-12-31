import XCTest
@testable import DailyMicroJournal

/// The cases of the Android app's `BackupTest`, and a backup that app wrote.
final class BackupTests: XCTestCase {
    private var folder: URL!

    private let written = SavedEntry(
        day: Day(epoch: 20_000), createdAt: 5, updatedAt: 9,
        draft: Draft(title: "A walk", content: "Line one\nLine \"two\" 😀", mood: 4, isFavorite: true,
                     tags: ["park"], photos: ["a.jpg", "b.mp4"]))
    private let moodOnly = SavedEntry(day: Day(epoch: 20_001), createdAt: 6, updatedAt: 6, draft: Draft(mood: 1))
    private let plain = SavedEntry(day: Day(epoch: 20_002), createdAt: 7, updatedAt: 7, draft: Draft(title: "No mood"))
    private let video = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0) })

    override func setUpWithError() throws {
        folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func directory(_ name: String, _ files: [String: Data] = [:]) throws -> URL {
        let url = folder.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for (file, data) in files { try data.write(to: url.appending(path: file)) }
        return url
    }

    private func names(in url: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: url.path))
    }

    private func backup(_ entries: [SavedEntry], from media: URL) throws -> URL {
        let url = folder.appending(path: "backup.zip")
        _ = try Backup.write(entries, to: url) { media.appending(path: $0) }
        return url
    }

    private func zip(_ files: [(String, String)]) throws -> URL {
        let url = folder.appending(path: "\(UUID().uuidString).zip")
        let writer = try ZipWriter(url: url)
        for (name, text) in files { try writer.add(name, data: Data(text.utf8)) }
        try writer.finish()
        return url
    }

    private func read(_ url: URL, into media: URL) throws -> Backup.Contents {
        try Backup.read(from: url) { media.appending(path: $0) }
    }

    func testBackupComesBackAsItWas() throws {
        let from = try directory("from", ["a.jpg": Data([1, 2, 3]), "b.mp4": video])
        let to = try directory("to")

        let contents = try read(backup([written, moodOnly, plain], from: from), into: to)

        XCTAssertEqual(contents.entries, [written, moodOnly, plain])
        XCTAssertEqual(contents.missing, 0)
        XCTAssertEqual(try names(in: to), ["a.jpg", "b.mp4"])
        XCTAssertEqual(try Data(contentsOf: to.appending(path: "b.mp4")), video)
    }

    func testAPhotoThatIsNotThereIsLeftOut() throws {
        let from = try directory("from", ["a.jpg": Data([1])])
        let url = folder.appending(path: "backup.zip")

        XCTAssertEqual(try Backup.write([written], to: url) { from.appending(path: $0) }, 1)
        let contents = try read(url, into: directory("to"))

        XCTAssertEqual(contents.missing, 1)
        XCTAssertEqual(contents.entries.first?.draft.photos, ["a.jpg"])
    }

    func testAFileAlreadyOnThePhoneIsKept() throws {
        let from = try directory("from", ["a.jpg": Data([1])])
        let to = try directory("to", ["a.jpg": Data([9])])

        let contents = try read(backup([written], from: from), into: to)

        XCTAssertEqual(contents.added, [])
        XCTAssertEqual(try Data(contentsOf: to.appending(path: "a.jpg")), Data([9]))
    }

    func testACutOffBackupLeavesNothingBehind() throws {
        let from = try directory("from", ["a.jpg": Data([1]), "b.mp4": video])
        let to = try directory("to")
        let whole = try Data(contentsOf: backup([written], from: from))
        let cut = folder.appending(path: "cut.zip")
        try whole.prefix(whole.count / 2).write(to: cut)

        XCTAssertThrowsError(try read(cut, into: to))
        XCTAssertEqual(try names(in: to), [])
    }

    func testADamagedFileInsideLeavesNothingBehind() throws {
        let from = try directory("from", ["a.jpg": Data([1]), "b.mp4": video])
        let to = try directory("to")
        let url = try backup([written], from: from)
        var bytes = try Data(contentsOf: url)
        // One byte of the video, which comes after the photo was already copied.
        let start = try XCTUnwrap(bytes.range(of: video.prefix(64))).lowerBound
        bytes[start + 10] ^= 0xFF
        try bytes.write(to: url)

        XCTAssertThrowsError(try read(url, into: to)) { XCTAssertEqual($0 as? BackupError, .damaged) }
        XCTAssertEqual(try names(in: to), [])
    }

    func testOtherFilesAreRefused() throws {
        let to = try directory("to")
        let notZip = folder.appending(path: "text.zip")
        try Data("not a zip".utf8).write(to: notZip)
        let cases: [(URL, BackupError)] = [
            (notZip, .notABackup),
            (try zip([("holiday.txt", "hello")]), .notABackup),
            (try zip([("journal.json", "{}")]), .notABackup),
            (try zip([("journal.json", #"{"app":"Moment","format":99,"entries":[]}"#)]), .newer),
            (try zip([("journal.json", #"{"app":"Moment","format":1,"entries":[{"day":1}]}"#)]), .damaged),
            (try zip([("journal.json", #"{"app":"Moment","format":1,"entries":[{"day":99999999999,"createdAt":1,"updatedAt":1,"title":"t","content":"","favorite":false,"tags":[],"photos":[]}]}"#)]), .damaged),
        ]
        for (url, expected) in cases {
            XCTAssertThrowsError(try read(url, into: to)) { XCTAssertEqual($0 as? BackupError, expected) }
        }
    }

    func testABackupCannotWriteOutsideThePhotoFolder() throws {
        let to = try directory("to")
        let entry = #"{"day":1,"createdAt":1,"updatedAt":1,"title":"t","content":"","favorite":false,"tags":[],"photos":["../escaped.jpg"]}"#
        let url = try zip([
            ("journal.json", #"{"app":"Moment","format":1,"entries":[\#(entry)]}"#),
            ("media/../escaped.jpg", "x"),
        ])

        let contents = try read(url, into: to)

        XCTAssertEqual(contents.entries.first?.draft.photos, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "escaped.jpg").path))
    }

    func testRestoringAddsAndUpdatesButNeverTakesAway() {
        func onPhone(_ createdAt: Int, _ updatedAt: Int) -> Entry {
            Entry(id: UUID(), day: Day(epoch: 20_000), createdAt: createdAt, updatedAt: updatedAt,
                  draft: Draft(title: "phone"))
        }
        func saved(_ createdAt: Int, _ updatedAt: Int, _ title: String) -> SavedEntry {
            SavedEntry(day: Day(epoch: 1), createdAt: createdAt, updatedAt: updatedAt, draft: Draft(title: title))
        }
        let phone = [onPhone(10, 25), onPhone(11, 30), onPhone(12, 35), onPhone(14, 1)]
        let newer = saved(12, 40, "newer")
        let new = saved(13, 13, "new")

        let plan = Backup.plan(onPhone: phone, backup: [
            saved(10, 20, "older"), saved(11, 30, "same"), newer, new, saved(12, 99, ""),
        ])

        XCTAssertEqual(plan.add, [new])
        XCTAssertEqual(plan.replace, [phone[2].id: newer])
    }

    /// Written by the Android app's `writeBackup`: deflated, with sizes after the data.
    private let fromAndroid = """
    UEsDBBQACAgIAHRLn10AAAAAAAAAAAAAAAAMAAAAam91cm5hbC5qc29uZY9NTsNADIWvMnrrUSGlKsrsuocTkCxMMimhyXg0dalQFYlj\
    sGPNObgQR8Cp+EmEF5YX7/l97wSKEQ633PsgsNCdWr+HuzuhSp7E1xuBy64vvydbXln0zDXcykJa6bz6N+ZI3c5cGDKihz6q6RluOTos\
    Gnri1IoKJR28RXxg4TEDtHiMW1XfL/q4QmlRcZCRxOGmDd5w8EU4XwXkyAXM59vri6mo+XhX2yHW/wnzPFcw2p4DIqUdysHO2qx/GmR/\
    DabI2RS5oW4/ZZ5BzhnWv7nloLKGU08j2vAFUEsHCNHg+sfbAAAAZwEAAFBLAwQUAAgICAB0S59dAAAAAAAAAAAAAAAACwAAAG1lZGlh\
    L2EuanBnAQMA/P8BAgNQSwcIHYC8VQgAAAADAAAAUEsDBBQACAgIAHRLn10AAAAAAAAAAAAAAAALAAAAbWVkaWEvYi5tcDQBLAHT/gAB\
    AgMEBQYHCAkKCwwNDg8QERITFBUWFxgZGhscHR4fICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj9AQUJDREVGR0hJSktMTU5P\
    UFFSU1RVVldYWVpbXF1eX2BhYmNkZWZnaGlqa2xtbm9wcXJzdHV2d3h5ent8fX5/gIGCg4SFhoeIiYqLjI2Oj5CRkpOUlZaXmJmam5yd\
    np+goaKjpKWmp6ipqqusra6vsLGys7S1tre4ubq7vL2+v8DBwsPExcbHyMnKy8zNzs/Q0dLT1NXW19jZ2tvc3d7f4OHi4+Tl5ufo6err\
    7O3u7/Dx8vP09fb3+Pn6AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMFBLBwjkfn/oMQEAACwB\
    AABQSwECFAAUAAgICAB0S59d0eD6x9sAAABnAQAADAAAAAAAAAAAAAAAAAAAAAAAam91cm5hbC5qc29uUEsBAhQAFAAICAgAdEufXR2A\
    vFUIAAAAAwAAAAsAAAAAAAAAAAAAAAAAFQEAAG1lZGlhL2EuanBnUEsBAhQAFAAICAgAdEufXeR+f+gxAQAALAEAAAsAAAAAAAAAAAAA\
    AAAAVgEAAG1lZGlhL2IubXA0UEsFBgAAAAADAAMArAAAAMACAAAAAA==
    """

    func testReadsABackupWrittenByAndroid() throws {
        let url = folder.appending(path: "android.zip")
        try XCTUnwrap(Data(base64Encoded: fromAndroid)).write(to: url)
        let to = try directory("to")

        let contents = try read(url, into: to)

        XCTAssertEqual(contents.entries, [
            SavedEntry(day: Day(epoch: 20_000), createdAt: 1_700_000_000_123, updatedAt: 1_700_000_000_999,
                       draft: Draft(title: "A walk / a talk", content: "Line one\nLine \"two\" 😀 café", mood: 4,
                                    isFavorite: true, tags: ["park"], photos: ["a.jpg", "b.mp4"])),
            SavedEntry(day: Day(epoch: 20_001), createdAt: 6, updatedAt: 6, draft: Draft(mood: 1)),
        ])
        XCTAssertEqual(try Data(contentsOf: to.appending(path: "a.jpg")), Data([1, 2, 3]))
        XCTAssertEqual(try Data(contentsOf: to.appending(path: "b.mp4")),
                       Data((0..<300).map { UInt8($0 % 251) }))
    }

    /// Android reads a backup from front to back, so a stored file must give its size before its data.
    func testEachStoredFileGivesItsSizeUpFront() throws {
        let from = try directory("from", ["a.jpg": Data([1, 2, 3])])
        let bytes = [UInt8](try Data(contentsOf: backup([plain], from: from)))
        XCTAssertEqual(Array(bytes[0..<4]), [0x50, 0x4B, 0x03, 0x04])
        XCTAssertEqual(bytes[6] & 0x08, 0, "no data descriptor")
        XCTAssertEqual(bytes[8], 0, "stored")
        XCTAssertNotEqual(bytes[18], 0, "size in the header")
    }
}
