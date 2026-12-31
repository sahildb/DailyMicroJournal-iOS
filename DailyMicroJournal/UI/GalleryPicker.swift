import Photos
import PhotosUI
import SwiftUI

enum PhotoAccess {
    /// Asks the first time, offering limited or full access. True if either was given.
    static func request() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }
}

/// The app's own grid of the photo library. The system's picker shows every photo whatever access was
/// given, so limited access would mean nothing with it.
struct GalleryPicker: View {
    /// The gallery stays up after this, until whoever shows it is ready to move on.
    let onAdd: ([PHAsset]) -> Void
    let onCancel: () -> Void

    @Environment(\.palette) private var palette
    @State private var library = Library()
    /// In the order they were tapped.
    @State private var chosen: [PHAsset] = []
    @State private var adding = false

    private static let limit = 10

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if library.limited { limitedNote }
                    if library.assets?.count == 0 {
                        Text("There are no photos or videos to show.")
                            .foregroundStyle(palette.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(32)
                    }
                    grid.disabled(adding)
                }
            }
            .scrollIndicators(.hidden)
            .background(palette.page)
            .navigationTitle(chosen.isEmpty ? "Gallery" : "\(chosen.count) of \(Self.limit) selected")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if adding {
                        // Photos kept in iCloud take a moment to arrive.
                        ProgressView()
                            .accessibilityLabel("Adding")
                    } else {
                        Button("Add") {
                            adding = true
                            onAdd(chosen)
                        }
                        .disabled(chosen.isEmpty)
                    }
                }
            }
        }
        .font(.bodyText)
        .foregroundStyle(palette.text)
        .tint(palette.accent)
        .task { library.start() }
        // A photo that access was taken away from cannot stay chosen.
        .onChange(of: library.assets) { _, assets in
            chosen.removeAll { assets?.contains($0) != true }
        }
    }

    /// Says why photos are missing, and how to get at them.
    private var limitedNote: some View {
        HStack(spacing: 12) {
            Text("You've allowed access to selected photos only.")
                .font(.footnoteText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("Select more photos", systemImage: "photo.badge.plus", action: selectMore)
                Button("Allow full access in Settings", systemImage: "gear", action: openSettings)
            } label: {
                Text("Manage").font(.action)
            }
        }
        .padding(16)
        .card(palette, radius: 16)
        .padding(.horizontal, screenPadding)
        .padding(.top, 8)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 2)], spacing: 2) {
            ForEach(0..<(library.assets?.count ?? 0), id: \.self) { index in
                if let asset = library.assets?.object(at: index) {
                    cell(asset).id(asset.localIdentifier)
                }
            }
        }
    }

    private func cell(_ asset: PHAsset) -> some View {
        let number = chosen.firstIndex(of: asset).map { $0 + 1 }
        let video = asset.mediaType == .video
        return Button {
            if let number {
                chosen.remove(at: number - 1)
            } else if chosen.count < Self.limit {
                chosen.append(asset)
            }
        } label: {
            AssetThumbnail(asset: asset)
                .overlay(alignment: .bottomTrailing) {
                    if video {
                        Text(Duration.seconds(asset.duration), format: .time(pattern: .minuteSecond))
                            .font(.label)
                            .foregroundStyle(.white)
                            .shadow(color: .black, radius: 2)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    ZStack {
                        Circle().fill(number == nil ? .black.opacity(0.25) : palette.accent)
                        Circle().strokeBorder(.white, lineWidth: 1.5)
                        if let number {
                            Text("\(number)").font(.label).foregroundStyle(palette.onAccent)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .padding(6)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(video ? "Video" : "Photo")
        .accessibilityValue(asset.creationDate?.formatted(date: .long, time: .shortened) ?? "")
        .accessibilityAddTraits(number == nil ? [] : .isSelected)
    }

    private func selectMore() {
        var top = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        if let top { PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// The photos and videos the app may read, newest first. With limited access these are only the ones
/// the person chose, and the list follows when they choose again.
@Observable
private final class Library: NSObject, PHPhotoLibraryChangeObserver {
    /// Nil until first read.
    private(set) var assets: PHFetchResult<PHAsset>?
    private(set) var limited = false
    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        PHPhotoLibrary.shared().register(self)
        reload()
    }

    deinit {
        if started { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    }

    /// Called away from the main thread.
    func photoLibraryDidChange(_ change: PHChange) {
        DispatchQueue.main.async { [weak self] in self?.reload() }
    }

    private func reload() {
        limited = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        assets = PHAsset.fetchAssets(with: options)
    }
}

private struct AssetThumbnail: View {
    let asset: PHAsset
    @Environment(\.palette) private var palette
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?

    var body: some View {
        // The picture only fills this square, so its shape cannot change the grid.
        palette.linen
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .contentShape(Rectangle())
            .onAppear(perform: load)
            .onDisappear {
                if let request { PHImageManager.default().cancelImageRequest(request) }
            }
    }

    private func load() {
        let options = PHImageRequestOptions()
        // Older photos may be in iCloud only.
        options.isNetworkAccessAllowed = true
        let side = 130 * scale
        request = PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: options
        ) { result, _ in
            if let result { image = result }
        }
    }
}
