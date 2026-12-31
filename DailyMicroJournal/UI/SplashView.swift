import SwiftUI

/// The diary is on screen already, drawn by the launch screen while the app loaded. Here it moves up
/// with a small bounce and the app's name rises under it, on the paper colour of the artwork in every
/// theme. `onPlayed` is called once it has played, to build the app behind: building it sooner would
/// hold the animation back. `onDone` follows.
struct SplashView: View {
    let onPlayed: () -> Void
    let onDone: () -> Void

    // The diary's size here must match the SplashDiary image, which the launch screen shows.
    private static let diary = CGSize(width: 120, height: 139.6)
    private static let nameWidth: CGFloat = 240
    private static let nameHeight = nameWidth * (158 / 794)
    private static let gap: CGFloat = 18

    @State private var lifted = false
    @State private var scale = 1.0
    @State private var named = false

    var body: some View {
        // Everything is placed from the centre of the whole screen, as the launch screen does.
        ZStack {
            Color("LaunchBackground")
            Image("SplashDiary")
                .resizable()
                .frame(width: Self.diary.width, height: Self.diary.height)
                .scaleEffect(scale)
                .offset(y: lifted ? -(Self.gap + Self.nameHeight) / 2 : 0)
                .accessibilityHidden(true)
            Image("Wordmark")
                .resizable()
                .frame(width: Self.nameWidth, height: Self.nameHeight)
                .offset(y: (Self.diary.height + Self.gap) / 2 + (named ? 0 : 24))
                .opacity(named ? 1 : 0)
                .accessibilityLabel("Moment")
        }
        .ignoresSafeArea()
        .task { await play() }
    }

    private func play() async {
        // The first frames of a cold start are slow. Animating through them would jump to the end.
        try? await Task.sleep(for: .milliseconds(100))
        // A soft spring goes a little past its mark and settles back.
        withAnimation(.spring(response: 0.55, dampingFraction: 0.6)) { lifted = true }
        withAnimation(.easeOut(duration: 0.22)) { scale = 1.1 }
        try? await Task.sleep(for: .milliseconds(220))
        withAnimation(.spring(response: 0.4, dampingFraction: 0.4)) { scale = 1 }
        try? await Task.sleep(for: .milliseconds(130))
        withAnimation(.easeOut(duration: 0.5)) { named = true }
        try? await Task.sleep(for: .milliseconds(1000))
        onPlayed()
        // Lets the app behind draw before fading to it.
        try? await Task.sleep(for: .milliseconds(50))
        onDone()
    }
}
