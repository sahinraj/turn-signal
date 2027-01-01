import SwiftUI
import TurnSignalCore

struct GeneralPage: View {
    @Bindable var model: AppModel
    var runSetup: () -> Void

    @State private var updateAnswer: String?
    @State private var isChecking = false
    @State private var isConfirmingRemoval = false

    var body: some View {
        Form {
            Section("Startup") {
                Toggle(isOn: Binding(get: { model.isOpenAtLogin }, set: { model.setOpenAtLogin($0) })) {
                    Explained("Open at login", "So alerts work without you thinking about it.")
                }
                Toggle(isOn: $model.settings.openWhenNeeded) {
                    Explained(
                        "Open by itself when an agent needs you",
                        "If the app was closed by a crash or an update. When you quit it yourself, it stays closed and alerts wait.")
                }
            }
            Section("Menu bar") {
                Toggle(isOn: $model.settings.showCount) {
                    Explained("Show how many are waiting", "A number beside the icon.")
                }
            }
            Section("Updates") {
                Toggle(isOn: $model.settings.checkForUpdates) {
                    Explained("Check for a new version when the app opens", "It asks GitHub for the latest release and sends nothing about you.")
                }
                LabeledContent("Version \(TurnSignal.version)") {
                    HStack {
                        if let answer = updateAnswer { Text(answer).foregroundStyle(Color.note) }
                        if model.newVersion != nil {
                            Link("Open the download page", destination: UpdateCheck.page)
                        } else {
                            Button("Check now") {
                                isChecking = true
                                Task {
                                    updateAnswer = await model.checkForUpdates()
                                    isChecking = false
                                }
                            }
                            .disabled(isChecking)
                        }
                    }
                }
            }
            Section("Setup") {
                LabeledContent("Setup guide") { Button("Open", action: runSetup) }
                LabeledContent {
                    Button("Remove…", role: .destructive) { isConfirmingRemoval = true }
                } label: {
                    Explained("Remove Turn Signal", "Takes its hooks out of every tool and deletes its settings and the Teams address.")
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove Turn Signal from this Mac?", isPresented: $isConfirmingRemoval) {
            Button("Remove and quit", role: .destructive) { model.removeEverything() }
        } message: {
            Text("Your own hooks stay as they are. Finder then shows the app, so you can move it to the Trash.")
        }
    }
}

struct ToolsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            ForEach(Tool.allCases, id: \.self) { tool in
                ToolSection(
                    tool: tool, state: model.hookStates[tool], settings: binding(for: tool), file: model.hookFile(of: tool),
                    preview: { model.preview(of: tool) }, connect: { model.connect(tool) },
                    disconnect: { model.disconnect(tool) })
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for tool: Tool) -> Binding<ToolSettings> {
        Binding(
            get: { model.settings.settings(for: tool) }, set: { model.settings.tools[tool.rawValue] = $0 })
    }
}

private struct ToolSection: View {
    var tool: Tool
    var state: HookState?
    @Binding var settings: ToolSettings
    var file: URL
    var preview: () -> String
    var connect: () -> Void
    var disconnect: () -> Void

    @State private var isShowingLines = false

    private var abilities: Abilities { Adapters.adapter(for: tool).abilities }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ToolBadge(tool: tool)
                VStack(alignment: .leading) {
                    Text(tool.displayName).font(.headline)
                    Text(stateText).font(.subheadline).foregroundStyle(Color.note)
                }
                Spacer()
                buttons
            }
            if state == .connected {
                Toggle(isOn: $settings.needsYou) { needsYouLabel }
                Toggle("Finished", isOn: $settings.finished)
                if abilities.failed { Toggle("Stopped on an error", isOn: $settings.failed) }
            }
            if let note = abilities.note {
                Text(note).font(.subheadline).foregroundStyle(Color.note)
            }
            if state == .notConnected || state == .connected {
                DisclosureGroup("The lines it adds", isExpanded: $isShowingLines) {
                    if isShowingLines { HookLines(file: file, text: preview()) }
                }
            }
        }
    }

    @ViewBuilder private var needsYouLabel: some View {
        switch (abilities.question, abilities.permission) {
        case (true, false): Explained("Needs you", "Questions only. It can't report permission prompts.")
        case (false, true): Explained("Needs you", "Permission prompts only. It can't report questions.")
        default: Explained("Needs you", "Questions and permission prompts.")
        }
    }

    private var stateText: LocalizedStringKey {
        switch state {
        case nil: "Looking…"
        case .notFound: "Not found on this Mac"
        case .notConnected: "Found, not connected"
        case .connected: "Connected"
        case .needsRepair: "Some of its hooks are gone or changed"
        case .unreadable(_, let line): "Its settings file has a mistake on line \(line)"
        }
    }

    @ViewBuilder private var buttons: some View {
        switch state {
        case nil, .notFound: EmptyView()
        case .notConnected: Button("Connect", action: connect).buttonStyle(.borderedProminent)
        case .connected: Button("Disconnect", action: disconnect)
        case .needsRepair:
            Button("Repair", action: connect).buttonStyle(.borderedProminent)
            Button("Disconnect", action: disconnect)
        case .unreadable(let file, _):
            Button("Show file") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
    }
}

struct HookLines: View {
    var file: URL
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("In \((file.path as NSString).abbreviatingWithTildeInPath). The file is backed up first.")
                .font(.subheadline)
                .foregroundStyle(Color.note)
            ScrollView([.horizontal, .vertical]) {
                Text(verbatim: text).font(.caption.monospaced()).textSelection(.enabled).padding(8)
            }
            .frame(maxHeight: 180)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 8))
        }
    }
}

struct AlertsPage: View {
    @Binding var settings: AppSettings

    var body: some View {
        Form {
            Section("When to message you") {
                Picker("Send alerts", selection: $settings.sendRule) {
                    Text("Always").tag(SendRule.always)
                    Text("Only when I'm away").tag(SendRule.whenAway)
                }
                Picker(selection: $settings.awayAfterMinutes) {
                    ForEach([1, 2, 5, 10, 15, 30], id: \.self) { Text($0 == 1 ? "1 minute" : "\($0) minutes").tag($0) }
                } label: {
                    Explained("Count me as away after", "Without touching the Mac. Locking it or putting it to sleep counts at once.")
                }
                Picker(selection: $settings.graceSeconds) {
                    Text("Don't wait").tag(0)
                    ForEach([10, 20, 30, 60], id: \.self) { Text("\($0) seconds").tag($0) }
                } label: {
                    Explained("When I'm at the Mac, wait first", "If you answer in that time, nothing is sent.")
                }
                Toggle(isOn: $settings.followMe) {
                    Explained("Follow me", "When you lock the Mac, you get one message about who is already waiting.")
                }
            }
            Section("How often") {
                Picker(selection: $settings.reminderMinutes) {
                    Text("Never").tag(0)
                    ForEach([5, 10, 30], id: \.self) { Text("Every \($0) minutes").tag($0) }
                } label: {
                    Explained("Remind me while an agent waits", "Up to \(settings.reminderLimit) times.")
                }
                Toggle(isOn: Binding(get: { settings.groupSeconds > 0 }, set: { settings.groupSeconds = $0 ? 15 : 0 })) {
                    Explained("Group alerts", "What happens within 15 seconds of a message becomes one more message, not several.")
                }
                Picker(selection: $settings.shortTaskSeconds) {
                    Text("None").tag(0)
                    Text("Under 30 seconds").tag(30)
                    Text("Under 1 minute").tag(60)
                    Text("Under 2 minutes").tag(120)
                    Text("Under 5 minutes").tag(300)
                } label: {
                    Explained("Skip \u{201C}finished\u{201D} for short tasks", "Antigravity doesn't say when a task starts, so you hear about its short ones too.")
                }
            }
            Section("Quiet hours") {
                Toggle(isOn: $settings.quietHours.isOn) {
                    Explained("Hold alerts for part of the day", "They wait, and what still matters arrives as one message when they end.")
                }
                if settings.quietHours.isOn {
                    DatePicker("From", selection: time(\.start), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: time(\.end), displayedComponents: .hourAndMinute)
                    LabeledContent("Starting on") { DayPicker(days: $settings.quietHours.days) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func time(_ minutes: WritableKeyPath<QuietHours, Int>) -> Binding<Date> {
        Binding {
            let value = settings.quietHours[keyPath: minutes]
            return Calendar.current.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            settings.quietHours[keyPath: minutes] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }
}

private struct DayPicker: View {
    @Binding var days: Set<Int>

    /// Starts the week where the person's calendar does.
    private var week: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(week, id: \.self) { day in
                Toggle(
                    Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1],
                    isOn: Binding(
                        get: { days.contains(day) }, set: { if $0 { days.insert(day) } else { days.remove(day) } })
                )
                .toggleStyle(.button)
                .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
            }
        }
    }
}

struct PrivacyPage: View {
    @Binding var detail: Detail

    var body: some View {
        Form {
            Section("What a message says") {
                Picker("Detail", selection: $detail) {
                    Text("Only which tool").tag(Detail.toolOnly)
                    Text("The tool and why it's waiting").tag(Detail.reason)
                    Text("The tool, why, and the folder's name").tag(Detail.reasonAndFolder)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                // Not LabeledContent, which lines the name up with the top of a tall value.
                HStack {
                    Text("On your phone")
                    Spacer()
                    PhonePreview(text: Wording.example(detail))
                }
                .accessibilityElement(children: .combine)
                if detail == .reasonAndFolder {
                    Label(
                        "A folder's name can give away what you're working on. If this chat belongs to a company, check that's fine.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.subheadline)
                    .foregroundStyle(Color.note)
                }
            }
            Section("Never sent, and never kept") {
                ForEach(["What you asked", "What the agent answered", "Code and commands", "Full file paths"], id: \.self) {
                    Label(LocalizedStringKey($0), systemImage: "nosign")
                }
            }
            Section("Where things are") {
                fact("Teams address", "Your login keychain")
                fact("History and settings", "A folder only you can read, on this Mac")
                fact("Tracking", "None")
            }
        }
        .formStyle(.grouped)
    }

    private func fact(_ name: LocalizedStringKey, _ value: LocalizedStringKey) -> some View {
        LabeledContent(name) { Text(value).foregroundStyle(Color.note) }
    }
}

struct PhonePreview: View {
    var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.fill").foregroundStyle(Color.lamp).accessibilityHidden(true)
            Text(verbatim: text).fontWeight(.medium)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 16))
    }
}

struct SoundsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Play a sound") {
                SoundPicker("When an agent needs you", $model.settings.needsYouSound) { model.playSound(.needsYou) }
                SoundPicker("When an agent finishes", $model.settings.finishedSound) { model.playSound(.finished) }
            }
            Section {
                Slider(value: $model.settings.soundVolume, in: 0.1...1) { Text("Volume") } minimumValueLabel: {
                    Image(systemName: "speaker").accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3").accessibilityHidden(true)
                }
            } header: {
                Text("How loud")
            } footer: {
                Text("The same two sounds for every tool. Quiet hours and pauses are silent too.").foregroundStyle(Color.note)
            }
        }
        .formStyle(.grouped)
    }
}

private struct SoundPicker: View {
    var title: LocalizedStringKey
    @Binding var sound: String
    var play: () -> Void

    init(_ title: LocalizedStringKey, _ sound: Binding<String>, play: @escaping () -> Void) {
        (self.title, self._sound, self.play) = (title, sound, play)
    }

    var body: some View {
        HStack {
            Picker(title, selection: $sound) {
                Text("None").tag(SoundPlayer.none)
                Divider()
                ForEach(SoundPlayer.choices) { Text($0.title).tag($0.name) }
            }
            Button("Play", systemImage: "play.circle", action: play)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(sound == SoundPlayer.none)
        }
    }
}

struct TeamsPage: View {
    @Bindable var model: AppModel
    @State private var isConfirmingRemoval = false

    var body: some View {
        Form {
            if model.hasAddress {
                Section {
                    LabeledContent("Address") {
                        HStack {
                            StatusPill(text: "Saved", symbol: "key.fill", color: .finished)
                            Button("Remove", role: .destructive) { isConfirmingRemoval = true }
                        }
                    }
                    LabeledContent {
                        Button("Send a test") { model.sendTest() }
                    } label: {
                        DeliveryLine(outbox: model.outbox)
                    }
                }
            }
            Section(model.hasAddress ? "Use another address" : "Add your address") {
                AddressField { model.setAddress($0) }
                DisclosureGroup("How to make one") { TeamsSteps() }
            }
            Section("If your phone stays silent") { PhoneChecklist() }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove the Teams address?", isPresented: $isConfirmingRemoval) {
            Button("Remove", role: .destructive) { model.removeAddress() }
        } message: {
            Text("Nothing reaches your phone until you add one again.")
        }
    }
}

struct DeliveryLine: View {
    var outbox: Outbox

    var body: some View {
        if let status = outbox.refusal {
            Explained("Teams turned it down (\(status))", "Make a new address in Workflows and paste it below.")
        } else if outbox.count > 0 {
            Explained("Sending…", "If Teams can't be reached, it goes out when it can.")
        } else if let date = outbox.lastDelivery {
            Explained("Working", "Teams accepted the last message on \(date, format: .dateTime.day().month().hour().minute()).")
        } else {
            Explained("Nothing sent yet", "A test shows whether your phone rings.")
        }
    }
}

/// Hides what's typed, because the address works like a password.
struct AddressField: View {
    /// Returns what's wrong, or nil.
    var save: (String) -> String?

    @State private var text = ""
    @State private var complaint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SecureField("Address", text: $text, prompt: Text("Paste the address from Workflows"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submit)
                Button("Save", action: submit).disabled(text.isEmpty)
            }
            if let complaint {
                Label(complaint, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.failed)
            } else {
                Text("It works like a password, so it's kept in your keychain and not shown again.").foregroundStyle(Color.note)
            }
        }
        .font(.subheadline)
        .onChange(of: text) { complaint = nil }
    }

    private func submit() {
        let result = save(text)
        // Cleared first, since a change clears the complaint.
        if result == nil { text = "" }
        complaint = result
    }
}

struct TeamsSteps: View {
    private static let steps: [LocalizedStringKey] = [
        "In Teams, open a chat only you are in, or a private channel.",
        "Open the chat's **More options** menu and choose **Workflows**.",
        "Pick the template that sends webhook alerts to a chat, sign in, and choose the chat.",
        "Press **Add workflow**, then copy the address it shows.",
        "Come back here and paste it.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Self.steps.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline) {
                    Text("\(index + 1).").monospacedDigit().foregroundStyle(Color.note)
                    Text(Self.steps[index])
                }
            }
            Text("On a work account, your company may have to allow Workflows or this webhook. If the template isn't there, ask your IT team.")
                .font(.subheadline)
                .foregroundStyle(Color.note)
                .padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PhoneChecklist: View {
    var body: some View {
        Explained(
            "Let Teams ring while you're at the Mac",
            "On the phone: Teams, your picture, Notifications, Block notifications, and turn off the one for when you're active on other devices.")
        Explained("Check the chat isn't muted", "Press and hold the chat in Teams on your phone.")
        Explained("Check Teams quiet hours and your phone's Focus", "Both can hold back a message that did arrive.")
    }
}
