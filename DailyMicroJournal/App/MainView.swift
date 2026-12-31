import SwiftUI

/// Four tabs, with every other screen pushed over them.
struct MainView: View {
    @Environment(Router.self) private var router
    @Environment(JournalStore.self) private var store
    @Environment(FileTasks.self) private var files
    @Environment(\.palette) private var palette
    /// True on an iPhone with a home button, which leaves no room under the tab bar by itself.
    @State private var flushBottom = false

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            TabView(selection: $router.tab) {
                tab(.home) { HomeView() }
                tab(.calendar) { CalendarView() }
                tab(.insights) { InsightsView() }
                tab(.settings) { SettingsView() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .timeline: MemoryTimelineView()
                case .favorites: FavoritesView()
                case .theme: ThemeView()
                case .editor(let target): EditorView(target: target, store: store)
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom == 0 } action: { flushBottom = $0 }
        .tint(palette.accent)
        .overlay(alignment: .bottom) { ToastView() }
        // Over the tab bar too, so that nothing is changed halfway through.
        .overlay {
            if let message = files.working { FileProgressView(message: message) }
        }
    }

    /// The system's tab bar cannot be made white or given more room around it, so each tab carries
    /// the app's own.
    private func tab(_ tab: AppTab, @ViewBuilder content: () -> some View) -> some View {
        content()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AppTabBar().padding(.bottom, flushBottom ? 16 : 0)
            }
            .toolbar(.hidden, for: .tabBar)
            .tag(tab)
    }
}

/// A white bar that floats clear of the screen's edges.
private struct AppTabBar: View {
    @Environment(Router.self) private var router
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            item(.home, "Home", "home")
            item(.calendar, "Calendar", "calendar")
            item(.insights, "Insights", "insights")
            item(.settings, "Settings", "settings")
        }
        .padding(10)
        // The shadow is on the white shape alone, or each icon and word would cast its own.
        .background {
            Capsule()
                .fill(palette.card)
                .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
        }
        .overlay { Capsule().strokeBorder(palette.edge) }
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func item(_ tab: AppTab, _ title: String, _ icon: String) -> some View {
        let selected = router.tab == tab
        return Button {
            router.tab = tab
        } label: {
            VStack(spacing: 2) {
                Image(selected ? "ic_tab_\(icon)_selected" : "ic_tab_\(icon)")
                Text(title)
                    .font(.dm(11, .medium, relativeTo: .caption2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? palette.accent : palette.text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(selected ? palette.linen : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
