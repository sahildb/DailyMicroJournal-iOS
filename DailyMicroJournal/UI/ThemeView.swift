import SwiftUI

/// The colour themes side by side. Nothing changes until Apply.
struct ThemeView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Router.self) private var router
    @Environment(\.palette) private var palette

    /// Nil until another theme is tapped.
    @State private var picked: ColorTheme?

    var body: some View {
        let chosen = picked ?? settings.color

        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(ColorTheme.allCases) { theme in
                    card(theme, selected: theme == chosen)
                }
            }
            .padding(.horizontal, screenPadding)
            .padding(.vertical, 16)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Apply theme") {
                settings.color = chosen
                router.pop()
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, screenPadding)
            .padding(.vertical, 16)
        }
        .page(palette)
        .navigationTitle("Theme selection")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func card(_ theme: ColorTheme, selected: Bool) -> some View {
        let sample = theme.sample
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            picked = theme
        } label: {
            VStack(spacing: 8) {
                // A tiny page in the theme's colours: its top bar over one card with two lines.
                VStack(alignment: .leading) {
                    line(sample.bar, width: 44, height: 8)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 3) {
                        line(sample.title, width: 52, height: 6)
                        line(sample.text, width: 36, height: 6)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 6))
                }
                .padding(10)
                .frame(height: 88)
                .background(sample.panel, in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    VStack(alignment: .leading) {
                        Text(theme.label).font(.smallTitle).lineLimit(1).minimumScaleFactor(0.8)
                        Text(theme == .warmCream ? "Default" : "Free")
                            .font(.tiny)
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer(minLength: 4)
                    if selected {
                        Icon("ic_check", size: 11)
                            .frame(width: 18, height: 18)
                            .overlay { Circle().strokeBorder(palette.text, lineWidth: 1.5) }
                    }
                }
            }
            .padding(12)
            .background(palette.card, in: shape)
            .overlay { shape.strokeBorder(selected ? palette.accent : palette.edge, lineWidth: selected ? 2 : 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func line(_ color: Color, width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(color).frame(width: width, height: height)
    }
}
