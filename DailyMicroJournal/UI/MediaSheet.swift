import SwiftUI

/// Where a photo or video can come from.
enum MediaSource: CaseIterable, Identifiable {
    case gallery, file, photo, video

    var id: Self { self }

    var label: String {
        switch self {
        case .gallery: "Select From Gallery"
        case .file: "Select From File"
        case .photo: "Take a Photo"
        case .video: "Record a Video"
        }
    }

    var icon: String {
        switch self {
        case .gallery: "ic_gallery"
        case .file: "ic_file"
        case .photo: "ic_camera"
        case .video: "ic_video"
        }
    }
}

/// The choices behind "Choose media". It only reports the choice. The caller closes the sheet and opens
/// the picker afterwards, as a picker cannot be presented while the sheet is still on the screen.
struct MediaSheet: View {
    let onPick: (MediaSource) -> Void
    @Environment(\.palette) private var palette
    /// The height of the content, so that the sheet is no taller than it needs to be.
    @State private var height: CGFloat = 360

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add to this memory")
                    .font(.section)
                    .accessibilityAddTraits(.isHeader)
                Text("A photo or video of the moment")
                    .font(.footnoteText)
                    .foregroundStyle(palette.secondaryText)
                    .padding(.bottom, 4)
                ForEach(MediaSource.allCases) { source in
                    row(source)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, screenPadding)
            .padding(.top, 32)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .font(.bodyText)
        .foregroundStyle(palette.text)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(palette.page)
    }

    private func row(_ source: MediaSource) -> some View {
        Button {
            onPick(source)
        } label: {
            HStack(spacing: 12) {
                Icon(source.icon, size: 20)
                    .foregroundStyle(palette.accent)
                    .frame(width: 36, height: 36)
                    .background(palette.soft, in: Circle())
                Text(source.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Chevron(forward: true)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(12)
            .card(palette, radius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
