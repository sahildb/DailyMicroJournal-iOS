import SwiftUI

/// One of the app's own line icons, in the colour around it.
struct Icon: View {
    let name: String
    var size: CGFloat = 20

    init(_ name: String, size: CGFloat = 20) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image(name)
            .resizable()
            .renderingMode(.template)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A rounded sheet of the card colour, with an edge when `outlined`.
    func card(_ palette: Palette, radius: CGFloat = 20, fill: Color? = nil, outlined: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(fill ?? palette.card, in: shape)
            .overlay { if outlined { shape.strokeBorder(palette.edge) } }
    }

    /// The page behind a screen. On wide screens the content keeps a readable width.
    func page(_ palette: Palette) -> some View {
        frame(maxWidth: 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.page.ignoresSafeArea())
    }

    /// The disc behind an icon in a screen's header, as on Android.
    func disc(_ palette: Palette) -> some View {
        frame(width: 40, height: 40)
            .background(palette.card, in: Circle())
            .contentShape(Circle())
    }

    /// The top of a screen that can be left, as on Android: a round back button, the title, and any
    /// actions. The app draws it itself, as the system's bar sets its buttons further in than the
    /// page's margin. `swipes` is off where leaving has to ask first.
    func screenHeader<Actions: View>(_ title: String, swipes: Bool = true, back: @escaping () -> Void,
                                     @ViewBuilder actions: () -> Actions = { EmptyView() }) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            ScreenHeader(title: title, back: back, actions: actions())
        }
        .navigationTitle(title)
        .toolbar(.hidden, for: .navigationBar)
        .background(SwipeBack(allowed: swipes))
    }

    /// For tab screens, which have no navigation bar: keeps scrolled content from under the clock.
    func statusBarBacking(_ color: Color) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(color.ignoresSafeArea(edges: .top))
        }
    }
}

private struct ScreenHeader<Actions: View>: View {
    let title: String
    let back: () -> Void
    let actions: Actions
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            // In the middle of the screen, however many buttons are at the sides.
            Text(title)
                .font(.screenTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 48)
                .accessibilityAddTraits(.isHeader)
                // The buttons keep their size, so the title grows only so far.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            HStack(spacing: 8) {
                BackButton(action: back)
                Spacer()
                actions
            }
        }
        .foregroundStyle(palette.text)
        .padding(.horizontal, screenPadding)
        .padding(.top, 2)
        .padding(.bottom, 12)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(palette.page.ignoresSafeArea(edges: .top))
    }
}

private struct BackButton: View {
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Icon("ic_arrow_back").foregroundStyle(palette.text).disc(palette)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}

/// Swiping in from the edge to go back, which the system turns off along with its own back button.
private struct SwipeBack: UIViewControllerRepresentable {
    let allowed: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.allowed = allowed
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var allowed = true
        private weak var system: UIGestureRecognizerDelegate?

        private var swipe: UIGestureRecognizer? { navigationController?.interactivePopGestureRecognizer }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let swipe, swipe.delegate !== self else { return }
            system = swipe.delegate
            swipe.delegate = self
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if swipe?.delegate === self { swipe?.delegate = system }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            allowed && (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

/// The wide button that carries a screen's main action.
struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color?
    var ink: Color?
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.action)
            .foregroundStyle(isEnabled ? ink ?? palette.onAccent : palette.secondaryText)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isEnabled ? fill ?? palette.accent : palette.linen, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Every switch, drawn like the one in the Android app, which is Material's.
struct AppSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        // Leaves the label out where `labelsHidden` asks for that.
        LabeledContent {
            Button {
                configuration.isOn.toggle()
            } label: {
                SwitchTrack(on: configuration.isOn)
            }
            .buttonStyle(.borderless)
        } label: {
            configuration.label
        }
        // Screen readers are given an ordinary switch, with its name once.
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private struct SwitchTrack: View {
    let on: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? palette.accent : palette.linen)
            Capsule().strokeBorder(on ? palette.accent : palette.outline, lineWidth: 2)
            // The knob is small while off and grows as it crosses.
            Circle()
                .fill(on ? palette.onAccent : palette.outline)
                .frame(width: on ? 24 : 16, height: on ? 24 : 16)
                .padding(.horizontal, on ? 4 : 8)
        }
        .frame(width: 52, height: 32)
        // Easier to hit than it looks.
        .contentShape(Rectangle().inset(by: -6))
        .animation(.easeInOut(duration: 0.15), value: on)
    }
}

/// The round + button floating over a list.
struct AddButton: View {
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Icon("ic_plus", size: 24)
                .foregroundStyle(palette.onAccent)
                .frame(width: 56, height: 56)
                .background(palette.accent, in: Circle())
        }
        .accessibilityLabel("New Entry")
        .padding(.horizontal, screenPadding)
        .padding(.vertical, 16)
    }
}

/// A small round button on the card colour.
struct CircleButton<Label: View>: View {
    var fill: Color?
    let action: () -> Void
    @ViewBuilder let label: Label
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            label
                .frame(width: 40, height: 40)
                .background(fill ?? palette.card, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// The app's chevron, which points back unless `forward`. It turns round in right-to-left languages.
struct Chevron: View {
    let forward: Bool
    var size: CGFloat = 20

    var body: some View {
        Icon("ic_chevron", size: size)
            .rotationEffect(.degrees(forward ? 180 : 0))
            .flipsForRightToLeftLayoutDirection(true)
    }
}

/// A choice in a row of filters or tags.
struct Pill: View {
    let label: String
    let selected: Bool
    var fill: Color?
    var ink: Color?
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let fill = fill ?? palette.accent
        Button(action: action) {
            Text(label)
                .font(.dm(14, .medium, relativeTo: .subheadline))
                .foregroundStyle(selected ? ink ?? palette.onAccent : palette.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(selected ? fill : palette.card, in: Capsule())
                .overlay { Capsule().strokeBorder(selected ? fill : palette.edge) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "All" and the five moods, scrolling sideways. 0 stands for all.
struct MoodFilter: View {
    let allLabel: String
    @Binding var mood: Int

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Pill(label: allLabel, selected: mood == 0) { mood = 0 }
                ForEach(Mood.allCases) { option in
                    Pill(label: option.label, selected: mood == option.rawValue) {
                        mood = mood == option.rawValue ? 0 : option.rawValue
                    }
                }
            }
            .padding(.horizontal, screenPadding)
        }
    }
}

/// A memory card's heart, in the theme's colour and filled for a favorite.
struct CardHeart: View {
    let isFavorite: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Icon(isFavorite ? "ic_heart_filled" : "ic_heart", size: 24)
                .foregroundStyle(palette.accent)
                // A wider touch area that takes no more room.
                .padding(8).contentShape(Rectangle()).padding(-8)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isFavorite ? "Remove favorite" : "Mark as favorite")
    }
}

/// Lays its children out like words, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            // The tolerance absorbs rounding: the second pass is given exactly the widest line's width.
            if x > 0 && x + size.width > width + 0.01 {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: widest, height: y + lineHeight), frames)
    }
}

struct ToastView: View {
    @Environment(Toaster.self) private var toaster

    var body: some View {
        ZStack {
            if let message = toaster.message {
                Text(message)
                    .font(.footnoteText)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 22))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 100)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: toaster.message)
        .allowsHitTesting(false)
        .onChange(of: toaster.message) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
    }
}
