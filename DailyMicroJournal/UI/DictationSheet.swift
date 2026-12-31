import SwiftUI

extension Dictation: Identifiable {}

/// A dialog in the middle of the screen, shown while listening. Done adds the words to the entry and
/// Cancel forgets them. Tapping outside does nothing, as that would lose the words by accident.
struct DictationSheet: View {
    let dictation: Dictation
    let onDone: () -> Void
    let onCancel: () -> Void
    @Environment(\.palette) private var palette
    @State private var shown = false
    @State private var wordsHeight: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.8).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                dialog
                // Turned sideways, or with very large text, it can be taller than the screen.
                ScrollView { dialog }
            }
        }
        .scrollIndicators(.hidden)
        .opacity(shown ? 1 : 0)
        .presentationBackground(.clear)
        .accessibilityAction(.escape, onCancel)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            withAnimation(.easeOut(duration: 0.2)) { shown = true }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var dialog: some View {
        VStack(spacing: 12) {
            Image(systemName: "mic.fill")
                .font(.system(size: 28))
                .foregroundStyle(palette.accent)
                .frame(width: 64, height: 64)
                .background(palette.soft, in: Circle())
            Text("Speak now").font(.section)
            Text(Duration.seconds(dictation.seconds), format: .time(pattern: .minuteSecond(padMinuteToLength: 2)))
                .font(.dm(28, relativeTo: .title))
            words
            HStack(spacing: 12) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(PrimaryButtonStyle(fill: palette.card, ink: palette.text))
                    .overlay { Capsule().strokeBorder(palette.edge) }
                Button("Done", action: onDone)
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(24)
        .card(palette, radius: 28)
        .frame(maxWidth: 360)
        .padding(20)
    }

    /// Only as tall as what has been said, up to a few lines.
    private var words: some View {
        ScrollView {
            Text(dictation.failed ? "Speech to text could not start on this device."
                 : dictation.text.isEmpty ? "Listening…" : dictation.text)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
        }
        // The newest words stay in view.
        .defaultScrollAnchor(.bottom)
        .frame(height: min(wordsHeight, 120))
    }
}
