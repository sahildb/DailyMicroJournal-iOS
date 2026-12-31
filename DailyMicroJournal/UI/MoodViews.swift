import SwiftUI

/// Two eyes and a mouth on the mood's circle.
struct MoodFace: View {
    let mood: Mood
    var circle: Color
    var line: Color
    var diameter: CGFloat = 48

    var body: some View {
        Canvas { context, size in
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(circle))
            // Drawn on a 48 unit grid. Small circles keep a face big enough to read.
            let u = max(min(size.width, size.height), 38) / 48
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: size.width / 2 + (x - 24) * u, y: size.height / 2 + (y - 24) * u)
            }
            for eye in [at(20.75, 22), at(27.25, 22)] {
                let radius = 1.6 * u
                context.fill(Path(ellipseIn: CGRect(x: eye.x - radius, y: eye.y - radius,
                                                    width: radius * 2, height: radius * 2)), with: .color(line))
            }
            let (halfWidth, y, bend): (CGFloat, CGFloat, CGFloat) = switch mood {
            case .great: (4.3, 26.5, 5)
            case .good: (3.2, 26.7, 3.2)
            case .okay: (3, 27, 0)
            case .low: (3.2, 28, -3.2)
            case .bad: (3.6, 28.7, -5)
            }
            var mouth = Path()
            mouth.move(to: at(24 - halfWidth, y))
            mouth.addQuadCurve(to: at(24 + halfWidth, y), control: at(24, y + bend))
            context.stroke(mouth, with: .color(line), style: StrokeStyle(lineWidth: 1.75 * u, lineCap: .round))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

/// The mood picker in its card, on Home and in the entry form. Only the chosen mood has a ring.
struct MoodCard: View {
    let title: String
    let chosen: Int?
    let onSelect: (Mood) -> Void
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.dm(17, .semibold, relativeTo: .headline))
                .padding(.horizontal, 20)
            HStack(spacing: 0) {
                ForEach(Mood.allCases) { mood in
                    option(mood)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func option(_ mood: Mood) -> some View {
        let tones = mood.tones(dark: colorScheme == .dark)
        let isChosen = mood.rawValue == chosen
        return Button {
            onSelect(mood)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if isChosen {
                        Circle().strokeBorder(tones.border, lineWidth: 3).frame(width: 56, height: 56)
                    }
                    MoodFace(mood: mood, circle: tones.circle, line: tones.face, diameter: isChosen ? 50 : 48)
                }
                // Always as tall as the ringed circle, so choosing does not move anything.
                .frame(height: 56)
                Text(mood.label)
                    .font(.dm(13, .medium, relativeTo: .caption))
                    .foregroundStyle(isChosen ? palette.text : palette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mood.label)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

struct MoodChip: View {
    let mood: Mood
    /// With a face, as on the memory cards, the label is taller.
    var face = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tones = mood.tones(dark: colorScheme == .dark)
        HStack(spacing: 5) {
            if face {
                MoodFace(mood: mood, circle: .clear, line: tones.face, diameter: 14)
                    .frame(width: 14, height: 14)
                    .overlay { Circle().strokeBorder(tones.face, lineWidth: 1.2) }
            }
            Text(mood.label).font(.label)
        }
        .foregroundStyle(tones.face)
        .padding(.horizontal, 10)
        .padding(.vertical, face ? 5 : 2)
        .background(tones.circle, in: Capsule())
    }
}
