import SwiftUI

/// Splash, then the lock screen if a PIN is set, then the app.
struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(JournalStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var splash = true
    @State private var splashPlayed = false
    /// The PIN is asked when the app is opened fresh, not on coming back to it. This is only kept in
    /// memory, so swiping the app away, or iOS closing it, locks it again.
    @State private var unlocked = false

    var body: some View {
        let palette = settings.color.palette(dark: colorScheme == .dark)
        ZStack {
            // The app is built behind the splash once that has played. The lock screen waits for it
            // to go, so that its Face ID prompt does not open over it.
            if splashPlayed || !splash {
                if settings.isLocked && !unlocked {
                    if !splash { LockView { unlocked = true } }
                } else {
                    MainView()
                }
            }
            if splash {
                SplashView(onPlayed: { splashPlayed = true },
                           onDone: { withAnimation(.easeOut(duration: 0.3)) { splash = false } })
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .environment(\.palette, palette)
        .foregroundStyle(palette.text)
        .font(.bodyText)
        .toggleStyle(AppSwitchStyle())
        // No scroll bars. Sheets and covers do not get this from here, so each of those sets it too.
        .scrollIndicators(.hidden)
        .onAppear {
            // Turning the lock on later must not lock the person out of the screen they are on.
            if !settings.isLocked { unlocked = true }
            applyAppearance()
            AppModel.refreshReminder(store: store, settings: settings)
        }
        .onChange(of: settings.theme) { applyAppearance() }
        .onChange(of: splash) { applyAppearance() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            store.refreshToday()
            // Days may have passed, or the clock or time zone changed.
            AppModel.refreshReminder(store: store, settings: settings)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            store.refreshToday()
        }
        // Keeps the journal out of the app switcher's preview while a PIN is set.
        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { _ in
            if settings.isLocked && unlocked { PrivacyCover.show() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in
            PrivacyCover.hide()
        }
    }

    /// Set on the window, so that sheets and alerts follow too. The splash is always light.
    private func applyAppearance() {
        let style: UIUserInterfaceStyle = switch (splash, settings.theme) {
        case (true, _), (_, .light): .light
        case (_, .dark): .dark
        case (_, .system): .unspecified
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap(\.windows) {
            window.overrideUserInterfaceStyle = style
        }
    }
}

/// A window over everything, sheets included.
@MainActor
private enum PrivacyCover {
    private static var window: UIWindow?

    static func show() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard window == nil, let scene = scenes.first else { return }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        cover.rootViewController = UIHostingController(rootView: ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            Image("SplashDiary")
        })
        cover.isHidden = false
        window = cover
    }

    static func hide() {
        window?.isHidden = true
        window = nil
    }
}

/// The navigation bar and tab bar in the app's own type.
enum Appearance {
    static func setUpBars() {
        guard let title = UIFont(name: "DMSans-SemiBold", size: 18),
              let tab = UIFont(name: "DMSans-Medium", size: 11) else { return }
        UINavigationBar.appearance().titleTextAttributes = [.font: title]
        UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .normal)
    }
}
