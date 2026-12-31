import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

private enum Permission: Identifiable {
    case camera, microphone, speech, photos

    var id: Self { self }

    var title: String {
        switch self {
        case .camera: "Camera permission needed"
        case .microphone: "Microphone permission needed"
        case .speech: "Speech recognition permission needed"
        case .photos: "Photo library permission needed"
        }
    }

    var message: String {
        switch self {
        case .camera: "To take photos and record videos, allow the camera in Settings."
        case .microphone: "To speak your text, allow the microphone in Settings."
        case .speech: "To speak your text, allow speech recognition in Settings."
        case .photos: "To add from your gallery, allow access to Photos in Settings."
        }
    }
}

struct EntryFormView: View {
    @Bindable var model: EditorModel
    let onViewMedia: (String) -> Void

    @Environment(JournalStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    @State private var pickingDate = false
    @State private var pickingSource = false
    @State private var chosenSource: MediaSource?
    @State private var pickingFiles = false
    @State private var camera: CameraMode?
    @State private var refused: Permission?
    @FocusState private var focus: Field?

    private enum Field {
        case title, content, tag
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heading
                writingCard
                MoodCard(title: "How did this moment feel?", chosen: model.draft.mood) { mood in
                    model.draft.mood = model.draft.mood == mood.rawValue ? nil : mood.rawValue
                }
                mediaSection
                tagSection
            }
            .padding(.horizontal, screenPadding)
            .padding(.vertical, 8)
            // The keyboard has no key to close it: a swipe down does, or a tap on an empty part of the page.
            .contentShape(Rectangle())
            .onTapGesture { focus = nil }
        }
        .scrollDismissesKeyboard(.interactively)
        // The spacing is for the field being typed in: all of its box stays above the button, not just the text.
        .safeAreaInset(edge: .bottom, spacing: 14) {
            Button("Save Memory", action: save)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canSave)
                .padding(.horizontal, screenPadding)
                .padding(.vertical, 10)
                .background(palette.page)
        }
        .alert(refused?.title ?? "", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } }),
               presenting: refused) { _ in
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text($0.message)
        }
        .fullScreenCover(item: Binding(get: { model.dictation }, set: { _ in })) { dictation in
            DictationSheet(dictation: dictation, onDone: keepDictation, onCancel: model.cancelDictation)
        }
        // The dialog fades in where it is, so the cover must not slide up.
        .transaction(value: model.dictation?.id) { $0.disablesAnimations = true }
        .onChange(of: scenePhase) { _, phase in
            // The microphone is not left on once the app is off the screen. What was said is kept.
            if phase == .background { keepDictation() }
        }
    }

    private func save() {
        model.addTag()
        focus = nil
        toaster.attempt { try model.save() }
    }

    // MARK: - Date and text

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today, in a few words...").font(.section)
            // A saved memory can be moved to another date. A new one has the day it was started on.
            if model.isNew {
                Text(model.day.fullText)
                    .font(.footnoteText)
                    .foregroundStyle(palette.secondaryText)
            } else {
                Button {
                    focus = nil
                    pickingDate = true
                } label: {
                    HStack(spacing: 8) {
                        Text(model.day.fullText).font(.footnoteText)
                        Icon("ic_pencil", size: 14).foregroundStyle(palette.accent)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(palette.card, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes the date")
                .fullScreenCover(isPresented: $pickingDate) {
                    DayPickerDialog(day: model.day, onPick: { model.day = $0 },
                                    onClose: { pickingDate = false })
                }
                // The dialog fades in where it is, so the cover must not slide up.
                .transaction(value: pickingDate) { $0.disablesAnimations = true }
            }
        }
    }

    /// Title and text on one sheet.
    private var writingCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Give this memory a name…", text: $model.draft.title)
                .font(.section)
                .textInputAutocapitalization(.sentences)
                .focused($focus, equals: .title)
                .submitLabel(.next)
                .onSubmit { focus = .content }
                .padding(16)
            Rectangle()
                .fill(focus == .title ? palette.line : palette.edge)
                .frame(height: 1)
                .padding(.horizontal, 16)
            TextField("Start with a little thought… What happened today?", text: $model.draft.content, axis: .vertical)
                .lineLimit(3...)
                .textInputAutocapitalization(.sentences)
                .focused($focus, equals: .content)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
            HStack {
                if model.transcribing {
                    Text("Turning speech into text…")
                        .font(.label)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                // The microphone sits in the bottom right corner of the text.
                Button {
                    Task { await speak() }
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.onAccent)
                        .frame(width: 34, height: 34)
                        .background(palette.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Speak to write")
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.bottom, 12)
        }
        .card(palette, radius: 24)
        // A tap that just misses the text must not close the keyboard.
        .onTapGesture {}
    }

    private func speak() async {
        focus = nil
        switch await Dictation.requestAccess() {
        case .noMicrophone: refused = .microphone
        case .noRecognition: refused = .speech
        case .allowed:
            do {
                try model.startDictation()
            } catch DictationError.unsupported {
                toaster.show("Speech to text isn't available on this device for your language")
            } catch {
                toaster.show("The microphone could not be opened")
            }
        }
    }

    private func keepDictation() {
        Task {
            if await model.keepDictation() == false { toaster.show("No words were heard") }
        }
    }

    // MARK: - Media

    /// What is attached to the entry, or an invitation to attach something.
    private var mediaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos & videos")
                .font(.smallTitle)
                .foregroundStyle(palette.secondaryText)
            VStack(spacing: 12) {
                if model.draft.photos.isEmpty {
                    Icon("ic_add_photo", size: 22)
                        .foregroundStyle(palette.accent)
                        .frame(width: 52, height: 52)
                        .background(palette.soft, in: Circle())
                    VStack(spacing: 6) {
                        Text("Keep a photo or clip with this note").font(.smallTitle)
                        Text("Your words are enough on their own, or add a quiet visual whenever you'd like.")
                            .foregroundStyle(palette.secondaryText)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.draft.photos, id: \.self) { name in
                                thumbnail(name)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                chooseMedia.padding(.horizontal, 32)
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .card(palette, radius: 24, fill: palette.card.opacity(0.7))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(palette.line.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            }
        }
    }

    private func thumbnail(_ name: String) -> some View {
        MediaTile(name: name, maxPixel: 400)
            .frame(width: 80, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { onViewMedia(name) }
            .overlay(alignment: .topTrailing) {
                Button {
                    model.removeMedia(name)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(4)
                }
                .accessibilityLabel("Remove from entry")
            }
    }

    private var chooseMedia: some View {
        Button {
            focus = nil
            pickingSource = true
        } label: {
            HStack(spacing: 8) {
                Icon("ic_photos", size: 18)
                Text(model.importing > 0 ? "Adding…" : "Choose media")
            }
            .font(.action)
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(palette.card, in: Capsule())
            .overlay { Capsule().strokeBorder(palette.edge) }
        }
        .buttonStyle(.plain)
        .disabled(model.importing > 0)
        .sheet(isPresented: $pickingSource, onDismiss: openChosenSource) {
            MediaSheet { source in
                chosenSource = source
                pickingSource = false
            }
        }
        .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.image, .movie],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { add(urls) }
        }
        .fullScreenCover(item: $camera) { mode in
            CameraPicker(mode: mode) { captured in
                camera = nil
                if let captured { add(captured) }
            }
            .ignoresSafeArea()
        }
    }

    /// Runs once the media sheet has gone. Nothing was chosen if it was swiped away.
    private func openChosenSource() {
        guard let source = chosenSource else { return }
        chosenSource = nil
        switch source {
        case .gallery: Task { await openGallery() }
        case .file: pickingFiles = true
        case .photo: Task { await openCamera(.photo) }
        case .video: Task { await openCamera(.video) }
        }
    }

    private func openGallery() async {
        if await PhotoAccess.request() {
            model.openGallery()
        } else {
            refused = .photos
        }
    }

    private func openCamera(_ mode: CameraMode) async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            toaster.show("This device has no camera")
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            refused = .camera
            return
        }
        // Without the microphone a video is recorded with no sound.
        if mode == .video { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        camera = mode
    }

    private func add(_ urls: [URL]) {
        let media = store.media
        importing { urls.map { MediaImport.store(fileAt: $0, in: media) } }
    }

    private func add(_ captured: Captured) {
        let media = store.media
        importing {
            switch captured {
            case .photo(let image): [image.jpegData(compressionQuality: 0.95).flatMap(media.importPhoto(data:))]
            case .video(let url): [media.importVideo(at: url)]
            }
        }
    }

    private func importing(_ work: @escaping @Sendable () async -> [String?]) {
        Task {
            if await !model.importMedia(work) { toaster.show("Some items could not be added") }
        }
    }

    // MARK: - Tags

    private var tagSection: some View {
        // Tags used before are offered again; tapping one adds or removes it.
        let offered = model.draft.tags + store.allTags.filter { !model.draft.tags.contains($0) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Tags").font(.smallTitle)
            if !offered.isEmpty {
                FlowLayout {
                    ForEach(offered, id: \.self) { name in
                        Pill(label: "#\(name)", selected: model.draft.tags.contains(name),
                             fill: palette.soft, ink: palette.text) {
                            model.toggleTag(name)
                        }
                    }
                }
            }
            HStack {
                TextField("Add a tag", text: $model.tagText)
                    .textInputAutocapitalization(.never)
                    .focused($focus, equals: .tag)
                    .submitLabel(.done)
                    .onSubmit(model.addTag)
                Button(action: model.addTag) {
                    Text("Add").font(.action).underline()
                }
                .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(palette.card, in: Capsule())
            .overlay { Capsule().strokeBorder(focus == .tag ? palette.line : palette.edge) }
        }
    }
}
