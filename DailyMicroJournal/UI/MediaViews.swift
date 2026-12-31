import AVFoundation
import AVKit
import ImageIO
import SwiftUI

/// Decodes stored photos and video frames, off the main thread, and keeps the recent ones.
enum ImageLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 96 << 20
        return cache
    }()

    private static func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(url.lastPathComponent)#\(maxPixel)" as NSString
    }

    /// Only what has been read already, without waiting.
    static func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    /// `maxPixel` limits the longer side.
    static func image(_ url: URL, maxPixel: Int) async -> UIImage? {
        let name = url.lastPathComponent
        let key = key(url, maxPixel)
        if let hit = cache.object(forKey: key) { return hit }
        let decoded = MediaStore.isVideo(name) ? await frame(url, maxPixel: maxPixel) : photo(url, maxPixel: maxPixel)
        guard let decoded else { return nil }
        let image = UIImage(cgImage: decoded)
        cache.setObject(image, forKey: key, cost: decoded.bytesPerRow * decoded.height)
        return image
    }

    private static func photo(_ url: URL, maxPixel: Int) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { MediaStore.downsampled($0, maxPixel: maxPixel) }
    }

    private static func frame(_ url: URL, maxPixel: Int) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        return try? await generator.image(at: .zero).image
    }
}

/// Loads a stored picture and hands it to `content`, which gets nil until it is there. `content`
/// must show something either way, or nothing starts the loading.
struct StoredImage<Content: View>: View {
    let name: String
    var maxPixel = 600
    @ViewBuilder let content: (UIImage?) -> Content
    @Environment(JournalStore.self) private var store
    @State private var loaded: (name: String, image: UIImage)?

    var body: some View {
        // One already in the cache is there from the first frame.
        content(loaded?.name == name ? loaded?.image : ImageLoader.cached(store.media.url(name), maxPixel: maxPixel))
            .task(id: name) {
                if let image = await ImageLoader.image(store.media.url(name), maxPixel: maxPixel) {
                    loaded = (name, image)
                }
            }
    }
}

private struct PlayBadge: View {
    var size: CGFloat = 56

    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: size * 0.4))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(.black.opacity(0.5), in: Circle())
    }
}

/// A photo or video frame cropped to fill the space it is given.
struct MediaTile: View {
    let name: String
    var maxPixel = 600
    @Environment(\.palette) private var palette

    var body: some View {
        StoredImage(name: name, maxPixel: maxPixel) { image in
            palette.linen
                .overlay {
                    if let image { Image(uiImage: image).resizable().scaledToFill() }
                }
                .overlay {
                    if MediaStore.isVideo(name) { PlayBadge(size: 32) }
                }
                .clipped()
        }
        .accessibilityElement()
        .accessibilityLabel(MediaStore.isVideo(name) ? "Video" : "Photo")
    }
}

/// A card's picture, as tall as the text beside it. Only the first one; the memory itself shows the
/// rest. Its HStack needs `fixedSize(horizontal: false, vertical: true)`.
struct CardImage: View {
    let names: [String]
    var width: CGFloat = 80
    var corner: CGFloat = 16
    @Environment(\.palette) private var palette

    var body: some View {
        if let name = names.first {
            let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
            // The picture only fills this box, so a tall photo cannot stretch the card.
            Color.clear
                .frame(width: width)
                .frame(minHeight: 64, maxHeight: .infinity)
                .overlay { MediaTile(name: name) }
                .clipShape(shape)
                .overlay { shape.strokeBorder(palette.edge) }
        }
    }
}

/// The width-to-height of a box that holds all of `image` with nothing around it. A very tall or
/// wide one is held to a limit, so it neither fills the screen nor shrinks to a strip.
func pictureRatio(_ image: UIImage?) -> CGFloat {
    guard let image, image.size.height > 0 else { return 4 / 3 }
    return min(max(image.size.width / image.size.height, 0.7), 2)
}

/// A photo or video frame shown whole, never cropped.
struct MediaBanner: View {
    let name: String
    let image: UIImage?
    @Environment(\.palette) private var palette

    var body: some View {
        palette.linen
            .overlay {
                if let image {
                    // A faded copy fills what the whole picture leaves over. Plain bars look like the
                    // page, and a neighbour of another shape would seem to be missing from the side.
                    Image(uiImage: image).resizable().scaledToFill().opacity(0.4)
                }
            }
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFit() }
            }
            .overlay {
                if MediaStore.isVideo(name) { PlayBadge() }
            }
            .clipped()
            .accessibilityElement()
            .accessibilityLabel(MediaStore.isVideo(name) ? "Play video" : "Photo")
    }
}

/// The entry's photos and videos, swiped through, with the neighbours peeking in at the sides. All
/// share the shape of the first, so the text below stays put while swiping.
struct MediaPager: View {
    let names: [String]
    let onOpen: (String) -> Void

    var body: some View {
        StoredImage(name: names.first ?? "", maxPixel: 1600) { first in
            let ratio = pictureRatio(first)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(names, id: \.self) { name in
                        Color.clear
                            .aspectRatio(ratio, contentMode: .fit)
                            .containerRelativeFrame(.horizontal)
                            .overlay {
                                StoredImage(name: name, maxPixel: 1600) { MediaBanner(name: name, image: $0) }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .contentShape(Rectangle())
                            .onTapGesture { onOpen(name) }
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            // A picture on its own lines up with the text.
            .contentMargins(.horizontal, names.count > 1 ? 32 : screenPadding, for: .scrollContent)
        }
    }
}

/// The entry's photos and videos full screen, gone through by swiping or the arrows.
struct MediaViewer: View {
    let names: [String]
    let start: String
    @Environment(\.dismiss) private var dismiss
    @Environment(JournalStore.self) private var store
    @State private var index = 0

    /// Dark enough for the controls to show over a white picture, and grey so that a control lying
    /// half on a picture keeps its shape.
    private let backdrop = Color(white: 0.19).opacity(0.75)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(names.enumerated()), id: \.element) { number, name in
                    Group {
                        // Only the video the swiping has come to rest on plays.
                        if MediaStore.isVideo(name) && number == index {
                            PlayerView(url: store.media.url(name))
                        } else {
                            still(name)
                        }
                    }
                    .tag(number)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .horizontal)

            if names.count > 1 {
                HStack {
                    control("Previous") { Chevron(forward: false) } action: { step(-1) }
                    Spacer()
                    control("Next") { Chevron(forward: true) } action: { step(1) }
                }
                .padding(.horizontal, 8)
            }
        }
        .overlay(alignment: .top) {
            ZStack(alignment: .trailing) {
                if names.count > 1 {
                    Text("\(index + 1)/\(names.count)")
                        .font(.action)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(backdrop, in: Capsule())
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                control("Close") { Image(systemName: "xmark") } action: { dismiss() }
            }
            .padding(.horizontal, 8)
        }
        .onAppear { index = max(names.firstIndex(of: start) ?? 0, 0) }
        .preferredColorScheme(.dark)
    }

    private func step(_ by: Int) {
        withAnimation { index = (index + by + names.count) % names.count }
    }

    private func still(_ name: String) -> some View {
        StoredImage(name: name, maxPixel: 2048) { image in
            Color.black
                .overlay {
                    if let image { Image(uiImage: image).resizable().scaledToFit() }
                }
                .overlay {
                    if MediaStore.isVideo(name) { PlayBadge() }
                }
                .accessibilityElement()
                .accessibilityLabel(MediaStore.isVideo(name) ? "Video" : "Photo")
        }
    }

    private func control(_ label: String, @ViewBuilder icon: () -> some View,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon()
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(backdrop, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

/// A video with the system's own controls, starting by itself.
private struct PlayerView: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .padding(.vertical, 56)
            .onAppear {
                // Sound even with the ringer switch off, as in Photos.
                try? AVAudioSession.sharedInstance().setCategory(.playback)
                try? AVAudioSession.sharedInstance().setActive(true)
                let player = AVPlayer(url: url)
                self.player = player
                player.play()
            }
            .onDisappear {
                player?.pause()
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
    }
}
