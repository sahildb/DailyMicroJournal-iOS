import SwiftUI

/// The PIN's boxes above the app's own number pad, so that no keyboard app sees the digits.
struct LockView: View {
    let onUnlock: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    @State private var pin = ""
    @State private var failures = 0
    @State private var message = ""
    @State private var busy = false
    /// Face ID has been asked for since the app last came to the front.
    @State private var asked = false

    /// 0 if not known. Then a key says that the PIN is complete.
    private var length: Int { settings.pinLength }
    private var biometric: Bool { settings.biometric && Biometrics.status == .ready }

    var body: some View {
        GeometryReader { geometry in
            let turned = geometry.size.width > geometry.size.height
            Group {
                if turned {
                    // Side by side on a turned phone, where one column would not fit.
                    HStack {
                        VStack(spacing: 24) { entry }.frame(maxWidth: .infinity)
                        VStack { keys }.frame(maxWidth: .infinity)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                        VStack(spacing: 32) { entry }
                            .padding(.top, 24)
                            .frame(maxHeight: .infinity, alignment: .top)
                        keys.padding(.bottom, 16)
                    }
                }
            }
            // Kept to a comfortable width on an iPad; two columns need twice that.
            .frame(maxWidth: turned ? 960 : 480)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.page.ignoresSafeArea())
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            // Only asked while the app is in front, or the prompt is refused and never shown.
            case .active where biometric && !asked:
                asked = true
                askBiometrics()
            case .background:
                asked = false
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var entry: some View {
        Text("Enter your Moment PIN").font(.section)
        boxes
        Text(message)
            .foregroundStyle(palette.danger)
            .multilineTextAlignment(.center)
    }

    /// A box for each digit, with a dot once it is typed. The digits themselves are never shown.
    private var boxes: some View {
        let count = length > 0 ? length : max(Pin.lengths.lowerBound, pin.count)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { index in
                let next = index == pin.count
                shape.fill(palette.card)
                    .overlay { shape.strokeBorder(next ? palette.text : palette.edge, lineWidth: next ? 2 : 1) }
                    .overlay {
                        if index < pin.count { Circle().fill(palette.text).frame(width: 12, height: 12) }
                    }
                    .aspectRatio(1, contentMode: .fit)
                    // As wide as there is room for, up to the usual size; eight boxes are narrower.
                    .frame(maxWidth: 56)
            }
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pin.count) of \(count) digits typed")
    }

    @ViewBuilder
    private var keys: some View {
        if biometric {
            Button {
                askBiometrics()
            } label: {
                Label("Use \(Biometrics.name)", systemImage: Biometrics.symbol)
                    .font(.section)
                    .padding(.vertical, 12)
            }
            .tint(palette.accent)
        }
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(["123", "456", "789"], id: \.self) { row in
                GridRow {
                    ForEach(Array(row), id: \.self) { digit in
                        key { type(digit) } label: { digitLabel(digit) }
                    }
                }
            }
            GridRow {
                if length > 0 {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                } else {
                    key(action: submit) { Image(systemName: "checkmark").font(.title2) }
                        .accessibilityLabel("Unlock")
                }
                key { type("0") } label: { digitLabel("0") }
                key {
                    if !busy { pin = String(pin.dropLast()) }
                } label: {
                    Image(systemName: "delete.left").font(.title2)
                }
                .accessibilityLabel("Delete")
            }
        }
        .padding(.horizontal, 16)
    }

    private func digitLabel(_ digit: Character) -> some View {
        Text(String(digit)).font(.largeHeading)
    }

    private func key(action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, minHeight: 68)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyStyle(pressed: palette.linen))
    }

    private func type(_ digit: Character) {
        guard !busy, pin.count < (length > 0 ? length : Pin.lengths.upperBound) else { return }
        pin.append(digit)
        message = ""
        if pin.count == length { submit() }
    }

    private func submit() {
        guard !busy, pin.count >= Pin.lengths.lowerBound, let stored = settings.pinHash else { return }
        busy = true
        let entered = pin
        Task {
            if await Task.detached(operation: { Pin.matches(entered, stored: stored) }).value {
                onUnlock()
            } else {
                pin = ""
                failures += 1
                // Slows down guessing.
                if failures >= 5 {
                    message = "Too many attempts. Wait 30 seconds."
                    try? await Task.sleep(for: .seconds(30))
                }
                message = "Wrong PIN"
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                AccessibilityNotification.Announcement(message).post()
            }
            busy = false
        }
    }

    private func askBiometrics() {
        Task {
            if await Biometrics.authenticate(reason: "Open your journal") { onUnlock() }
        }
    }
}

private struct KeyStyle: ButtonStyle {
    let pressed: Color
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(palette.text)
            .background(configuration.isPressed ? pressed : .clear, in: RoundedRectangle(cornerRadius: 20))
    }
}
