import Photos
import SwiftUI
import UniformTypeIdentifiers

/// Copies picked photos and videos into private storage. Nothing is added to the journal here; the
/// form does that when the person saves.
enum MediaImport {
    /// A photo or video from the library, which may first have to be fetched from iCloud.
    static func store(_ asset: PHAsset, in media: MediaStore) async -> String? {
        if asset.mediaType == .video { return await storeVideo(asset, in: media) }
        let data: Data? = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        return data.flatMap(media.importPhoto(data:))
    }

    private static func storeVideo(_ asset: PHAsset, in media: MediaStore) async -> String? {
        let resources = PHAssetResource.assetResources(for: asset)
        // The edited video if there is one, or else the original.
        guard let resource = resources.first(where: { $0.type == .fullSizeVideo })
                ?? resources.first(where: { $0.type == .video }) else { return nil }
        let fileExtension = (resource.originalFilename as NSString).pathExtension
        let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(fileExtension)")
        defer { try? FileManager.default.removeItem(at: copy) }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        do {
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: copy, options: options)
        } catch {
            return nil
        }
        return media.importVideo(at: copy)
    }

    /// A file from the Files app, which may still have to be downloaded.
    static func store(fileAt url: URL, in media: MediaStore) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var name: String?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) {
            name = media.importFile(at: $0)
        }
        return name
    }
}

enum CameraMode: Identifiable {
    case photo, video

    var id: Self { self }
}

enum Captured: Sendable {
    case photo(UIImage)
    case video(URL)
}

/// The system camera.
struct CameraPicker: UIViewControllerRepresentable {
    let mode: CameraMode
    /// Nil when the person cancels.
    let onFinish: (Captured?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [(mode == .video ? UTType.movie : UTType.image).identifier]
        picker.cameraCaptureMode = mode == .video ? .video : .photo
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onFinish: (Captured?) -> Void

        init(onFinish: @escaping (Captured?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                onFinish(.video(url))
            } else {
                onFinish((info[.originalImage] as? UIImage).map(Captured.photo))
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
