import SwiftUI

private struct ViewedMedia: Identifiable {
    let id: String
}

/// One screen for reading a saved entry and for writing: the entry's details, or the form.
struct EditorView: View {
    @State private var model: EditorModel
    @State private var confirmLeave = false
    @State private var confirmDelete = false
    @State private var viewing: ViewedMedia?
    @State private var sharing = false

    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(\.palette) private var palette

    init(target: EditorTarget, store: JournalStore) {
        _model = State(initialValue: EditorModel(target: target, store: store))
    }

    var body: some View {
        Group {
            if model.editing {
                EntryFormView(model: model) { viewing = ViewedMedia(id: $0) }
            } else {
                EntryDetailView(model: model) { viewing = ViewedMedia(id: $0) }
            }
        }
        .page(palette)
        .navigationTitle(model.editing ? (model.isNew ? "New Memory" : "Edit Memory") : "Memory")
        .navigationBarTitleDisplayMode(.inline)
        // The form asks before leaving, so it has its own way back and no swipe.
        .navigationBarBackButtonHidden(model.editing)
        .toolbarBackground(palette.page, for: .navigationBar)
        .toolbar { toolbar }
        .alert("Save changes?", isPresented: $confirmLeave) {
            if model.canSave {
                Button("Save") {
                    toaster.attempt {
                        try model.save()
                        // Saving already shows the reading view.
                        if !model.openedFromReading { router.pop() }
                    }
                }
            }
            Button("Discard", role: .destructive) {
                if model.openedFromReading {
                    model.stopEditing()
                } else {
                    model.discard()
                    router.pop()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.draft.title.isBlank ? "A memory needs a title before it can be saved."
                 : "This memory has changes that are not saved yet.")
        }
        .alert("Delete this memory?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                toaster.attempt {
                    try model.delete()
                    router.pop()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This moment will be permanently removed from your local journal.")
        }
        .fullScreenCover(item: $viewing) { media in
            MediaViewer(names: model.draft.photos, start: media.id)
        }
        .background {
            Color.clear.sheet(isPresented: $sharing) {
                ShareSheet(items: shareItems).presentationDetents([.medium, .large])
            }
        }
        .background {
            Color.clear.fullScreenCover(isPresented: mediaCoverIsShown) { mediaCover }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.editing {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: leave) {
                    Image(systemName: "chevron.backward").fontWeight(.semibold)
                }
                .accessibilityLabel("Back")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            let favorite = model.draft.isFavorite
            Button {
                toaster.attempt { try model.toggleFavorite() }
            } label: {
                Icon(favorite ? "ic_heart_filled" : "ic_heart")
                    .foregroundStyle(favorite ? palette.accent : palette.secondaryText)
            }
            .accessibilityLabel(favorite ? "Remove favorite" : "Mark as favorite")
            if !model.editing {
                Menu {
                    Button("Share memory", systemImage: "square.and.arrow.up") { sharing = true }
                    Button("Delete memory", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More options")
            }
        }
    }

    private func leave() {
        model.addTag()
        if model.dirty {
            confirmLeave = true
        } else if model.openedFromReading {
            model.stopEditing()
        } else {
            router.pop()
        }
    }

    /// The entry's text and media, for whichever app the person chooses.
    private var shareItems: [Any] {
        let text = [model.day.longText, model.draft.title, model.draft.content]
            .filter { !$0.isBlank }
            .joined(separator: "\n\n")
        return [text] + model.draft.photos.map { model.store.media.url($0) }
    }

    // MARK: - Gallery and cropping

    private var nextToCrop: String? {
        model.toCrop.first { model.draft.photos.contains($0) }
    }

    /// One cover for the gallery and the crop screen, so that one can follow the other directly.
    private var mediaCoverIsShown: Binding<Bool> {
        Binding(get: { model.editing && (model.pickingGallery || nextToCrop != nil) },
                set: {
                    if !$0 {
                        model.closeGallery()
                        model.stopCropping()
                    }
                })
    }

    @ViewBuilder
    private var mediaCover: some View {
        if let name = nextToCrop {
            CropScreen(
                name: name,
                number: model.cropTotal - model.toCrop.count + 1,
                total: model.cropTotal,
                busy: model.cropping,
                onCrop: { part in
                    Task {
                        if await !model.crop(name, to: part) { toaster.show("The photo could not be cropped") }
                    }
                },
                onKeep: { model.keepWhole(name) },
                onClose: model.stopCropping)
            .id(name)
            .environment(model.store)
        } else if model.cropTotal == 0 {
            // Stays while the cover slides away, after Cancel or when only videos were chosen.
            GalleryPicker(onAdd: { assets in
                model.addFromGallery(assets) { toaster.show("Some items could not be added") }
            }, onCancel: model.closeGallery)
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
