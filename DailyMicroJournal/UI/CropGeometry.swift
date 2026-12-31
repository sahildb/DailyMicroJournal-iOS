import CoreGraphics

/// The crop box, and how the photo under it is zoomed and moved. Both are measured in the space the
/// whole photo takes up at first, which counts as 1 wide and 1 high.
struct CropState: Equatable {
    static let wholePhoto = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// How many times its first size a photo can be zoomed to.
    static let maxZoom: CGFloat = 5

    var box = wholePhoto
    var zoom: CGFloat = 1
    var shift = CGPoint.zero

    /// Where the photo now is.
    var photo: CGRect { CGRect(x: shift.x, y: shift.y, width: zoom, height: zoom) }
    /// What is inside the box, as fractions of the photo: the part a crop keeps.
    var part: CGRect { box.asPart(of: photo) }

    /// Zoomed `by` times, with what is at `around` staying there.
    func zoomed(by factor: CGFloat, around: CGPoint) -> CropState {
        var next = min(zoom * factor, Self.maxZoom)
        if next < 1.01 { next = 1 }
        var result = self
        result.zoom = next
        result.shift = CGPoint(x: around.x - (around.x - shift.x) * (next / zoom),
                               y: around.y - (around.y - shift.y) * (next / zoom))
        return result.held()
    }

    func moved(by: CGPoint) -> CropState {
        var result = self
        result.shift = CGPoint(x: shift.x + by.x, y: shift.y + by.y)
        return result.held()
    }

    /// The photo never leaves any of the box empty, and unzoomed it is back where it began.
    private func held() -> CropState {
        // Grows over the first quarter of zooming, so the photo does not jump on the way back.
        let free = min(max((zoom - 1) * 4, 0), 1)
        var result = self
        result.shift = CGPoint(
            x: min(max(shift.x, 1 - zoom + free * (box.maxX - 1)), free * box.minX),
            y: min(max(shift.y, 1 - zoom + free * (box.maxY - 1)), free * box.minY))
        return result
    }
}

/// Which sides of the crop box go with the finger. All four move the box as it is.
struct Grip: Equatable {
    var left, top, right, bottom: Bool

    static let wholeBox = Grip(left: true, top: true, right: true, bottom: true)
}

/// What a finger at `point` takes hold of: a corner, a side, the whole box, or nothing.
func gripAt(_ box: CGRect, _ point: CGPoint, reach: CGFloat) -> Grip? {
    guard box.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
    // In a small box a finger can be within reach of both sides. The nearer one wins.
    let left = abs(point.x - box.minX) <= reach && abs(point.x - box.minX) <= abs(point.x - box.maxX)
    let right = !left && abs(point.x - box.maxX) <= reach
    let top = abs(point.y - box.minY) <= reach && abs(point.y - box.minY) <= abs(point.y - box.maxY)
    let bottom = !top && abs(point.y - box.maxY) <= reach
    return left || top || right || bottom ? Grip(left: left, top: top, right: right, bottom: bottom) : .wholeBox
}

extension CGRect {
    /// This box after the finger moved, kept inside `frame` and no smaller than `least` either way.
    func dragged(_ grip: Grip, by: CGPoint, frame: CGRect, least: CGFloat) -> CGRect {
        if grip == .wholeBox {
            return offsetBy(dx: max(min(by.x, frame.maxX - maxX), frame.minX - minX),
                            dy: max(min(by.y, frame.maxY - maxY), frame.minY - minY))
        }
        let left = grip.left ? max(min(minX + by.x, maxX - least), frame.minX) : minX
        let top = grip.top ? max(min(minY + by.y, maxY - least), frame.minY) : minY
        let right = grip.right ? min(max(maxX + by.x, minX + least), frame.maxX) : maxX
        let bottom = grip.bottom ? min(max(maxY + by.y, minY + least), frame.maxY) : maxY
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// This rect, given as fractions of `frame`, in the frame's own measure.
    func within(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + minX * frame.width, y: frame.minY + minY * frame.height,
               width: width * frame.width, height: height * frame.height)
    }

    /// This rect as fractions of `frame`.
    func asPart(of frame: CGRect) -> CGRect {
        CGRect(x: (minX - frame.minX) / frame.width, y: (minY - frame.minY) / frame.height,
               width: width / frame.width, height: height / frame.height)
    }
}
