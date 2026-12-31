import SwiftUI

/// Offers to cut a just added photo down. `onCrop` gets the part to keep, as fractions of the photo.
/// `onKeep` keeps this photo whole, and `onClose` also every one still waiting.
struct CropScreen: View {
    let name: String
    let number: Int
    let total: Int
    let busy: Bool
    let onCrop: (CGRect) -> Void
    let onKeep: () -> Void
    let onClose: () -> Void

    @Environment(\.palette) private var palette
    @State private var crop = CropState()
    @State private var grip: Grip?

    /// How much one tap of a zoom button does.
    private let zoomStep: CGFloat = 1.5
    /// Keeps the corners within a finger's reach, and clear of the screen's edges.
    private let margin: CGFloat = 32

    var body: some View {
        // All its pixels, to still be sharp zoomed in.
        StoredImage(name: name, maxPixel: 2048) { image in
            VStack(spacing: 0) {
                topBar
                canvas(image)
                zoomRow
                buttons(ready: image != nil)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        ZStack(alignment: .leading) {
            Text(total > 1 ? "Crop photo \(number)/\(total)" : "Crop photo")
                .font(.section)
                .frame(maxWidth: .infinity)
            Button(action: onClose) {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .disabled(busy)
            .accessibilityLabel("Close")
        }
        .padding(8)
    }

    /// Where the picture is drawn: whole, centred, and `margin` or more from the edges.
    private func frame(of image: UIImage, in area: CGSize) -> CGRect {
        let scale = min((area.width - 2 * margin) / image.size.width, (area.height - 2 * margin) / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return CGRect(x: (area.width - size.width) / 2, y: (area.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    private func canvas(_ image: UIImage?) -> some View {
        GeometryReader { geometry in
            Canvas { context, size in
                guard let image else { return }
                let frame = frame(of: image, in: size)
                let box = crop.box.within(frame)
                context.draw(Image(uiImage: image), in: crop.photo.within(frame))
                // What will be cut away is dimmed.
                var outside = Path(CGRect(origin: .zero, size: size))
                outside.addRect(box)
                context.fill(outside, with: .color(.black.opacity(0.65)), style: FillStyle(eoFill: true))

                var grid = Path()
                for third in 1...2 {
                    let x = box.minX + box.width * CGFloat(third) / 3
                    let y = box.minY + box.height * CGFloat(third) / 3
                    grid.move(to: CGPoint(x: x, y: box.minY))
                    grid.addLine(to: CGPoint(x: x, y: box.maxY))
                    grid.move(to: CGPoint(x: box.minX, y: y))
                    grid.addLine(to: CGPoint(x: box.maxX, y: y))
                }
                context.stroke(grid, with: .color(.white.opacity(0.4)), lineWidth: 1)
                context.stroke(Path(box), with: .color(.white), lineWidth: 1)

                let arm = min(24, box.width / 2, box.height / 2)
                var corners = Path()
                func corner(_ x: CGFloat, _ y: CGFloat, _ across: CGFloat, _ down: CGFloat) {
                    corners.move(to: CGPoint(x: x + arm * across, y: y))
                    corners.addLine(to: CGPoint(x: x, y: y))
                    corners.addLine(to: CGPoint(x: x, y: y + arm * down))
                }
                corner(box.minX, box.minY, 1, 1)
                corner(box.maxX, box.minY, -1, 1)
                corner(box.minX, box.maxY, 1, -1)
                corner(box.maxX, box.maxY, -1, -1)
                context.stroke(corners, with: .color(.white),
                               style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            .overlay {
                if let image {
                    let frame = frame(of: image, in: geometry.size)
                    TouchPad(began: { grip = gripAt(crop.box.within(frame), $0, reach: 28) },
                             dragged: { drag($0, in: frame) },
                             pinched: { pinch(around: $0, by: $1, moved: $2, in: frame) })
                }
            }
        }
    }

    private func drag(_ by: CGPoint, in frame: CGRect) {
        if let grip, grip != .wholeBox || crop.zoom == 1 {
            let bounds = crop.photo.within(frame).intersection(frame)
            let least = min(48, bounds.width, bounds.height)
            let box = crop.box.within(frame).dragged(grip, by: by, frame: bounds, least: least)
            crop.box = box.asPart(of: frame)
        } else if crop.zoom > 1 {
            crop = crop.moved(by: CGPoint(x: by.x / frame.width, y: by.y / frame.height))
        }
    }

    private func pinch(around: CGPoint, by factor: CGFloat, moved: CGPoint, in frame: CGRect) {
        let middle = CGPoint(x: (around.x - frame.minX) / frame.width, y: (around.y - frame.minY) / frame.height)
        crop = crop.zoomed(by: factor, around: middle)
            .moved(by: CGPoint(x: moved.x / frame.width, y: moved.y / frame.height))
    }

    private var zoomRow: some View {
        let center = CGPoint(x: crop.box.midX, y: crop.box.midY)
        return HStack {
            Button {
                crop = crop.zoomed(by: 1 / zoomStep, around: center)
            } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44)
            }
            .disabled(busy || crop.zoom <= 1)
            .accessibilityLabel("Zoom out")
            Text("\((Double(crop.zoom) * 10).rounded() / 10, format: .number)×")
                .font(.action)
                .frame(width: 64)
            Button {
                crop = crop.zoomed(by: zoomStep, around: center)
            } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44)
            }
            .disabled(busy || crop.zoom >= CropState.maxZoom)
            .accessibilityLabel("Zoom in")
        }
        .font(.system(size: 20))
    }

    private func buttons(ready: Bool) -> some View {
        HStack(spacing: 12) {
            Button("Use full photo", action: onKeep)
                .buttonStyle(PrimaryButtonStyle(fill: Color.white.opacity(0.15), ink: .white))
                .disabled(busy)
            Button(busy ? "Cropping…" : "Crop") {
                let part = crop.part
                let whole = abs(part.minX) < 0.001 && abs(part.minY) < 0.001
                    && abs(part.width - 1) < 0.001 && abs(part.height - 1) < 0.001
                if whole { onKeep() } else { onCrop(part) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy || !ready)
        }
        .padding(16)
    }
}

/// Reports fingers as they move. The ready-made drag and pinch gestures wait before they start, which
/// leaves the box a little behind the finger.
private struct TouchPad: UIViewRepresentable {
    let began: (CGPoint) -> Void
    let dragged: (CGPoint) -> Void
    /// The middle of the fingers before moving, how much they spread and how far the middle went.
    let pinched: (CGPoint, CGFloat, CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        update(view)
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        update(view)
    }

    private func update(_ view: TouchView) {
        view.began = began
        view.dragged = dragged
        view.pinched = pinched
    }

    final class TouchView: UIView {
        var began: (CGPoint) -> Void = { _ in }
        var dragged: (CGPoint) -> Void = { _ in }
        var pinched: (CGPoint, CGFloat, CGPoint) -> Void = { _, _, _ in }
        /// A finger left over from a pinch does nothing, or things would jump to it.
        private var hasPinched = false

        private func active(_ event: UIEvent?) -> [UITouch] {
            (event?.touches(for: self) ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            // Only the first finger of a gesture takes hold.
            guard active(event).count == touches.count, let first = touches.first else { return }
            hasPinched = false
            began(first.location(in: self))
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            let fingers = active(event)
            if fingers.count > 1 {
                hasPinched = true
                let before = fingers.map { $0.previousLocation(in: self) }
                let now = fingers.map { $0.location(in: self) }
                let (oldMiddle, oldSpread) = middle(before)
                let (newMiddle, newSpread) = middle(now)
                pinched(oldMiddle, oldSpread > 0 ? newSpread / oldSpread : 1,
                        CGPoint(x: newMiddle.x - oldMiddle.x, y: newMiddle.y - oldMiddle.y))
            } else if !hasPinched, let finger = fingers.first {
                let now = finger.location(in: self)
                let before = finger.previousLocation(in: self)
                dragged(CGPoint(x: now.x - before.x, y: now.y - before.y))
            }
        }

        private func middle(_ points: [CGPoint]) -> (CGPoint, CGFloat) {
            let count = CGFloat(points.count)
            let center = CGPoint(x: points.map(\.x).reduce(0, +) / count, y: points.map(\.y).reduce(0, +) / count)
            let spread = points.map { hypot($0.x - center.x, $0.y - center.y) }.reduce(0, +) / count
            return (center, spread)
        }
    }
}
