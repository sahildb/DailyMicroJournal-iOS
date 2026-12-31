import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The photos and videos in the app's private storage. The database keeps only their names.
///
/// Imported images are always re-encoded as `.jpg`, and any other extension is a video. The Android
/// app and backup files rely on the same rule.
struct MediaStore: Sendable {
    let folder: URL

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    static func isVideo(_ name: String) -> Bool { !name.hasSuffix(".jpg") }

    private static func newName(_ fileExtension: String) -> String {
        "\(UUID().uuidString.lowercased()).\(fileExtension)"
    }

    // MARK: - Importing

    /// Stores a picked image upright and at most 2048px on its longer side. Its metadata, the place
    /// it was taken among it, is left behind. Nil if it cannot be read.
    func importPhoto(data: Data) -> String? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(store)
    }

    func importPhoto(at source: URL) -> String? {
        CGImageSourceCreateWithURL(source as CFURL, nil).flatMap(store)
    }

    private func store(_ source: CGImageSource) -> String? {
        guard let image = Self.downsampled(source, maxPixel: 2048) else { return nil }
        return writePhoto(image)
    }

    func importVideo(at source: URL) -> String? {
        var fileExtension = source.pathExtension.lowercased()
        // A video must never be taken for a photo.
        if fileExtension.isEmpty || fileExtension == "jpg" { fileExtension = "mov" }
        let name = Self.newName(fileExtension)
        do {
            try FileManager.default.copyItem(at: source, to: url(name))
            // The copy keeps the original's date, which would make it look old enough to clean up.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url(name).path)
            return name
        } catch {
            try? FileManager.default.removeItem(at: url(name))
            return nil
        }
    }

    /// Imports a file of either kind.
    func importFile(at source: URL) -> String? {
        let type = UTType(filenameExtension: source.pathExtension)
        if type?.conforms(to: .movie) == true { return importVideo(at: source) }
        return importPhoto(at: source)
    }

    static func downsampled(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            // Decoded here, off the main thread, and not when it is first drawn.
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func writePhoto(_ image: CGImage) -> String? {
        let name = Self.newName("jpg")
        guard let destination = CGImageDestinationCreateWithURL(
            url(name) as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: url(name))
            return nil
        }
        return name
    }

    // MARK: - Cropping and removing

    /// Copies part of a stored photo to a new one, the sides given as fractions of its width and
    /// height. Nil if that failed.
    func crop(_ name: String, to part: CGRect) -> String? {
        guard let source = CGImageSourceCreateWithURL(url(name) as CFURL, nil),
              let whole = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let x = min(max(Int((part.minX * CGFloat(whole.width)).rounded()), 0), whole.width - 1)
        let y = min(max(Int((part.minY * CGFloat(whole.height)).rounded()), 0), whole.height - 1)
        let width = min(max(Int((part.width * CGFloat(whole.width)).rounded()), 1), whole.width - x)
        let height = min(max(Int((part.height * CGFloat(whole.height)).rounded()), 1), whole.height - y)
        guard let cut = whole.cropping(to: CGRect(x: x, y: y, width: width, height: height)) else { return nil }
        return writePhoto(cut)
    }

    func delete(_ names: [String]) {
        for name in names { try? FileManager.default.removeItem(at: url(name)) }
    }

    func removeOrphans(used: Set<String>, olderThan cutoff: Date) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where !used.contains(file.lastPathComponent) {
            let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modified, modified < cutoff { try? FileManager.default.removeItem(at: file) }
        }
    }
}
