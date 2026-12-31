import ImageIO
import UIKit

/// The journal as an A4 PDF. It looks the same on every phone and theme: dark ink on white, which
/// also prints well.
enum PDFExport {
    private static let ink = UIColor(rgb: 0x30352F)
    private static let muted = UIColor(rgb: 0x7A7C73)
    private static let sage = UIColor(rgb: 0x536344)
    /// Enough to print a half-width photo sharply without making a huge file.
    private static let photoPixels = 700

    /// Writes `memories`, in the order given, with their photos.
    static func write(_ memories: [SavedEntry], to url: URL, media: (String) -> URL) throws {
        func style(_ face: String, _ size: CGFloat, _ color: UIColor) -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = size * 0.2
            return [.font: UIFont(name: face, size: size) ?? .systemFont(ofSize: size),
                    .foregroundColor: color, .paragraphStyle: paragraph]
        }
        let heading = style("DMSans-Bold", 24, sage)
        let meta = style("DMSans-Regular", 9.5, muted)
        let title = style("DMSans-SemiBold", 14, ink)
        let body = style("DMSans-Regular", 11, ink)
        let tags = style("DMSans-SemiBold", 9.5, sage)

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: Pages.size))
        try renderer.writePDF(to: url) { context in
            let pages = Pages(context: context, footer: meta)
            pages.text("Moment", heading)
            let count = memories.count == 1 ? "1 memory" : "\(memories.count) memories"
            var range = ""
            if let first = memories.map(\.day).min(), let last = memories.map(\.day).max() {
                range = first == last ? "  ·  \(first.mediumText)" : "  ·  \(first.mediumText) – \(last.mediumText)"
            }
            pages.text("My journal  ·  \(count)\(range)", meta)
            pages.rule()

            for memory in memories {
                let draft = memory.draft
                // A date is not left alone at the foot of a page.
                pages.keep(80)
                var facts = [memory.day.fullText]
                if let mood = Mood(value: draft.mood) { facts.append("Mood: \(mood.label)") }
                if draft.isFavorite { facts.append("Favorite") }
                pages.text(facts.joined(separator: "  ·  "), meta)
                if !draft.title.isBlank { pages.text(draft.title, title) }
                if !draft.content.isBlank { pages.text(draft.content.trimmed, body) }
                if !draft.tags.isEmpty { pages.text(draft.tags.map { "#\($0)" }.joined(separator: "  "), tags) }
                let photos = draft.photos.filter { !MediaStore.isVideo($0) }
                for start in stride(from: 0, to: photos.count, by: 2) {
                    autoreleasepool {
                        let row = photos[start..<min(start + 2, photos.count)]
                        pages.photos(row.compactMap { load(media($0)) })
                    }
                }
                let videos = draft.photos.count - photos.count
                if videos > 0 {
                    let what = videos == 1 ? "1 video" : "\(videos) videos"
                    pages.text("\(what) (a PDF cannot play video)", meta)
                }
                pages.rule()
            }
            pages.finish()
        }
    }

    /// The photo, no larger than the PDF needs and kept as a JPEG, which keeps the file small.
    /// Nil if it cannot be read.
    private static func load(_ file: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let small = MediaStore.downsampled(source, maxPixel: photoPixels),
              let data = UIImage(cgImage: small).jpegData(compressionQuality: 0.85),
              let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true,
                                  intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image)
    }

    /// Puts blocks one under another, going on to a new page when one is full.
    private final class Pages {
        static let size = CGSize(width: 595, height: 842)
        private static let margin: CGFloat = 48
        private static let width = size.width - 2 * margin
        private static let bottom = size.height - margin
        private static let photoGap: CGFloat = 8
        private static let photoHeight: CGFloat = 200

        private let context: UIGraphicsPDFRendererContext
        private let footer: [NSAttributedString.Key: Any]
        private var number = 0
        private var y = margin

        init(context: UIGraphicsPDFRendererContext, footer: [NSAttributedString.Key: Any]) {
            self.context = context
            self.footer = footer
            turn()
        }

        func finish() {
            let label = String(number) as NSString
            let width = label.size(withAttributes: footer).width
            label.draw(at: CGPoint(x: (Self.size.width - width) / 2, y: Self.size.height - Self.margin * 0.75),
                       withAttributes: footer)
        }

        private func turn() {
            if number > 0 { finish() }
            context.beginPage()
            number += 1
            y = Self.margin
        }

        /// Starts a new page unless `height` still fits on this one.
        func keep(_ height: CGFloat) {
            if y + height > Self.bottom && y > Self.margin { turn() }
        }

        /// Wrapped text, carried over to the next page line by line.
        func text(_ string: String, _ attributes: [NSAttributedString.Key: Any]) {
            let storage = NSTextStorage(string: string, attributes: attributes)
            let layout = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: Self.width, height: .greatestFiniteMagnitude))
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            storage.addLayoutManager(layout)
            layout.ensureLayout(for: container)

            var lines: [(glyphs: NSRange, frame: CGRect)] = []
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { frame, _, _, glyphs, _ in
                lines.append((glyphs, frame))
            }
            var line = 0
            while line < lines.count {
                let top = lines[line].frame.minY
                var end = line
                while end < lines.count && y + lines[end].frame.maxY - top <= Self.bottom { end += 1 }
                if end == line {
                    if y > Self.margin {
                        turn()
                        continue
                    }
                    end = line + 1  // Taller than a page by itself.
                }
                let glyphs = NSUnionRange(lines[line].glyphs, lines[end - 1].glyphs)
                layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: Self.margin, y: y - top))
                y += lines[end - 1].frame.maxY - top
                line = end
            }
            y += 5
        }

        /// Up to two photos side by side.
        func photos(_ row: [UIImage]) {
            guard !row.isEmpty else { return }
            let cell = (Self.width - Self.photoGap) / 2
            let sizes = row.map { image in
                let scale = min(cell / image.size.width, Self.photoHeight / image.size.height)
                return CGSize(width: image.size.width * scale, height: image.size.height * scale)
            }
            let height = sizes.map(\.height).max() ?? 0
            keep(height)
            for (index, image) in row.enumerated() {
                let left = Self.margin + CGFloat(index) * (cell + Self.photoGap)
                image.draw(in: CGRect(origin: CGPoint(x: left, y: y), size: sizes[index]))
            }
            y += height + Self.photoGap
        }

        /// A line between two memories.
        func rule() {
            y += 6
            if y < Self.bottom {
                UIColor(rgb: 0xE7E0D6).setFill()
                context.fill(CGRect(x: Self.margin, y: y, width: Self.width, height: 1))
            }
            y += 14
        }
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
