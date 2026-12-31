import SwiftUI
import UniformTypeIdentifiers

/// The rows under "Data & Backup", with what each asks before going on.
private enum DataAction: CaseIterable {
    case pdf, backup, restore

    var icon: String {
        switch self {
        case .pdf: "ic_settings_pdf"
        case .backup: "ic_settings_backup"
        case .restore: "ic_settings_restore"
        }
    }

    var title: String {
        switch self {
        case .pdf: "PDF export"
        case .backup: "Local backup"
        case .restore: "Restore backup"
        }
    }

    var message: String {
        switch self {
        case .pdf:
            "Puts your memories and their photos in one file. It is not locked with your PIN, so anyone who has the file can read it."
        case .backup:
            "Saves your journal, with photos and videos, in one file. The file is not locked, so keep it somewhere private."
        case .restore:
            "Adds the memories from a backup file to your journal. Nothing is deleted. If a memory is in both, the newer one is kept."
        }
    }

    var confirm: String {
        switch self {
        case .pdf: "Save PDF"
        case .backup: "Save"
        case .restore: "Choose file"
        }
    }
}

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(JournalStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(FileTasks.self) private var files
    @Environment(\.palette) private var palette

    @State private var pinSheet = false
    @State private var securitySheet = false
    @State private var timeSheet = false
    @State private var offerBiometrics = false
    /// Set while the PIN sheet is open, to make the offer once it has closed.
    @State private var offerAfterPin = false
    @State private var notificationsRefused = false
    @State private var asking: DataAction?
    @State private var choosingBackup = false
    @State private var movingExport = false

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Settings")
                    .font(.screenTitle)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                premium
                journaling
                group("Preferences") {
                    Button {
                        router.push(.theme)
                    } label: {
                        row("ic_settings_theme", "Theme selection") {
                            Text(settings.color.label)
                                .font(.footnoteText)
                                .foregroundStyle(palette.secondaryText)
                            Chevron(forward: true)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Text("Appearance").font(.smallTitle).foregroundStyle(palette.secondaryText)
                appearance
                security
                dataAndBackup
                Text("Your journal stays on this phone and is not backed up to the cloud. Uninstalling the app deletes it, so save a backup now and then.")
                    .font(.footnoteText)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, screenPadding)
            .padding(.vertical, 16)
        }
        .page(palette)
        .statusBarBacking(palette.page)
        .onChange(of: files.export?.file, initial: true) { _, file in movingExport = file != nil }
        .fileMover(isPresented: $movingExport, file: files.export?.file) { result in
            files.exportFinished(result)
        } onCancellation: {
            files.discardExport()
        }
    }

    // MARK: - Appearance

    /// Light, dark or whatever the phone is set to, as three separate buttons.
    private var appearance: some View {
        HStack(spacing: 10) {
            ForEach(ThemeMode.allCases) { mode in
                let selected = settings.theme == mode
                Button {
                    settings.theme = mode
                } label: {
                    Text(mode.label)
                        .font(.action)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? palette.soft : palette.card, in: Capsule())
                        .overlay { Capsule().strokeBorder(selected ? palette.line : palette.edge) }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    // MARK: - Premium

    private var premium: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Moment Premium").font(.smallTitle)
                Text("Unlimited photos, PDF export & custom themes")
                    .font(.footnoteText)
                    .foregroundStyle(palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Upgrade") { toaster.show("Premium is coming soon") }
                .buttonStyle(PrimaryButtonStyle())
                .fixedSize()
        }
        .padding(16)
        .card(palette, fill: palette.soft)
        .foregroundStyle(palette.text)
    }

    // MARK: - Journaling

    private var reminderDate: Date {
        Calendar.current.date(bySettingHour: settings.reminderMinutes / 60, minute: settings.reminderMinutes % 60,
                              second: 0, of: Date()) ?? Date()
    }

    private var reminderText: String {
        guard settings.reminderOn else { return "Off" }
        let time = reminderDate.formatted(date: .omitted, time: .shortened)
        return "\(time) every \(settings.reminderMinutes >= 17 * 60 ? "evening" : "day")"
    }

    private var journaling: some View {
        @Bindable var settings = settings
        return group("Journaling") {
            // The row changes the time; the switch turns the reminder on and off.
            HStack(spacing: 0) {
                Button {
                    timeSheet = true
                } label: {
                    row("ic_settings_reminder", "Daily reminder", subtitle: reminderText) {}
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes the time")
                Toggle("Daily reminder", isOn: Binding(get: { settings.reminderOn }, set: setReminder))
                    .labelsHidden()
                    .padding(.trailing, 16)
            }
            divider
            row("ic_settings_prompts", "Daily writing prompts") {
                Toggle("Daily writing prompts", isOn: $settings.prompts).labelsHidden()
            }
        }
        .sheet(isPresented: $timeSheet) {
            ReminderTimeSheet(time: reminderDate) { minutes in
                settings.reminderMinutes = minutes
                AppModel.refreshReminder(store: store, settings: settings)
            }
        }
        .alert("Notifications are off", isPresented: $notificationsRefused) {
            Button("Open Settings", action: openSystemSettings)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow notifications in system settings to get reminders.")
        }
    }

    private func setReminder(_ on: Bool) {
        Task {
            if on {
                guard await Reminder.requestPermission() else {
                    notificationsRefused = true
                    return
                }
            }
            settings.reminderOn = on
            AppModel.refreshReminder(store: store, settings: settings)
        }
    }

    // MARK: - Privacy

    private var security: some View {
        group("Privacy & Security") {
            row("ic_settings_lock", "App Lock") {
                Toggle("App Lock", isOn: Binding(
                    get: { settings.isLocked },
                    set: { on in if on { pinSheet = true } else { settings.removePin() } }))
                    .labelsHidden()
            }
            divider
            Button {
                if settings.isLocked { securitySheet = true } else { pinSheet = true }
            } label: {
                row("ic_settings_pin", "PIN protection & \(Biometrics.name)") { Chevron(forward: true) }
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $pinSheet, onDismiss: offerIfNeeded) {
            NavigationStack {
                PinSetupForm { pin in
                    // Offered once, when the lock is first turned on.
                    offerAfterPin = !settings.isLocked && !settings.biometric && Biometrics.status == .ready
                    pinSheet = false
                    Task { await settings.setPin(pin) }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { pinSheet = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $securitySheet) { SecuritySheet() }
        .alert("Unlock with \(Biometrics.name)?", isPresented: $offerBiometrics) {
            Button("Turn on", action: turnOnBiometrics)
            Button("Not now", role: .cancel) {}
        } message: {
            Text("You can open Moment with \(Biometrics.name). Your PIN keeps working too.")
        }
    }

    private func offerIfNeeded() {
        if offerAfterPin { offerBiometrics = true }
        offerAfterPin = false
    }

    // Only on once the phone has recognised the person, so it is known to work.
    private func turnOnBiometrics() {
        Task {
            if await Biometrics.authenticate(reason: "Turn on \(Biometrics.name) unlock") {
                settings.biometric = true
            }
        }
    }

    // MARK: - Data

    private var dataAndBackup: some View {
        group("Data & Backup") {
            ForEach(DataAction.allCases, id: \.self) { action in
                if action != .pdf { divider }
                Button {
                    choose(action)
                } label: {
                    row(action.icon, action.title) { Chevron(forward: true) }
                }
                .buttonStyle(.plain)
            }
        }
        .alert(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { action in
            Button(action.confirm) { run(action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        .fileImporter(isPresented: $choosingBackup, allowedContentTypes: [.zip]) { result in
            if case .success(let url) = result { files.restore(from: url, into: store) }
        }
        .background {
            // An alert of its own needs a view of its own.
            Color.clear.alert(
                files.outcome?.title ?? "",
                isPresented: Binding(get: { files.outcome != nil }, set: { if !$0 { files.outcome = nil } }),
                presenting: files.outcome
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { outcome in
                Text(outcome.message)
            }
        }
    }

    private func choose(_ action: DataAction) {
        let nothing = switch action {
        case .pdf: store.moments.isEmpty
        case .backup: store.entries.isEmpty
        case .restore: false
        }
        if nothing {
            files.outcome = FileTasks.Outcome(title: "Nothing to save yet", message: "Write a memory first.")
        } else {
            asking = action
        }
    }

    private func run(_ action: DataAction) {
        switch action {
        case .pdf: files.exportPDF(from: store)
        case .backup: files.backUp(from: store)
        case .restore: choosingBackup = true
        }
    }

    // MARK: - Rows

    /// A heading over one card of related rows.
    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.smallTitle).foregroundStyle(palette.secondaryText)
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity)
                .card(palette)
        }
    }

    private func row(_ icon: String, _ title: String, subtitle: String? = nil,
                     @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 12) {
            Icon(icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.tiny).foregroundStyle(palette.secondaryText)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var divider: some View {
        Divider().overlay(palette.edge)
    }
}

private func openSystemSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}

private struct ReminderTimeSheet: View {
    @State var time: Date
    let onDone: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker("Reminder time", selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .navigationTitle("Reminder time")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                            onDone((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.height(320)])
    }
}

/// Face ID and changing the PIN, once there is one.
private struct SecuritySheet: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var addFirst = false
    @State private var changingPin = false

    var body: some View {
        NavigationStack {
            Form {
                // Also offered before a face is saved on the phone, to say how to add one.
                if Biometrics.status != .unavailable {
                    Toggle("Unlock with \(Biometrics.name)", isOn: Binding(
                        get: { settings.biometric && Biometrics.status == .ready },
                        set: setBiometric))
                }
                Button("Change PIN") { changingPin = true }
            }
            .navigationTitle("PIN & \(Biometrics.name)")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $changingPin) {
                PinSetupForm { pin in
                    changingPin = false
                    Task { await settings.setPin(pin) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Set up \(Biometrics.name) first", isPresented: $addFirst) {
                Button("Open Settings", action: openSystemSettings)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Moment cannot use \(Biometrics.name) yet. Set it up in the phone's settings, and allow it for Moment, then turn this on.")
            }
        }
        .presentationDetents([.medium])
        .scrollIndicators(.hidden)
    }

    private func setBiometric(_ on: Bool) {
        guard on else {
            settings.biometric = false
            return
        }
        guard Biometrics.status == .ready else {
            addFirst = true
            return
        }
        Task {
            if await Biometrics.authenticate(reason: "Turn on \(Biometrics.name) unlock") {
                settings.biometric = true
            }
        }
    }
}

private struct PinSetupForm: View {
    let onSave: (String) -> Void
    @State private var pin = ""
    @State private var repeated = ""
    @FocusState private var focused: Bool

    var body: some View {
        Form {
            Section {
                field("New PIN", $pin).focused($focused)
                field("Repeat PIN", $repeated)
            } footer: {
                Text("Use 4 to 8 digits. A forgotten PIN cannot be recovered.")
            }
        }
        .navigationTitle("Set a PIN")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { onSave(pin) }
                    .disabled(!Pin.lengths.contains(pin.count) || pin != repeated)
            }
        }
        .onAppear { focused = true }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .keyboardType(.numberPad)
            .onChange(of: text.wrappedValue) { _, value in
                // The lock screen's pad types 0 to 9, whatever digits this keyboard shows.
                let digits = value.compactMap(\.wholeNumberValue).filter { $0 < 10 }.map(String.init).joined()
                let kept = String(digits.prefix(Pin.lengths.upperBound))
                if kept != value { text.wrappedValue = kept }
            }
    }
}
