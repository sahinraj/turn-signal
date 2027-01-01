import SwiftUI
import TurnSignalCore

/// The first run: tools, address, test. It can be closed at any point and picked up from Settings.
struct SetupView: View {
    enum Step: Int, CaseIterable { case welcome, tools, address, test }

    static let size = NSSize(width: 560, height: 540)

    @Bindable var model: AppModel
    var finish: () -> Void

    @State private var step: Step
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel, step: Step = .welcome, finish: @escaping () -> Void) {
        (self.model, self.finish) = (model, finish)
        _step = State(initialValue: step)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch step {
                    case .welcome: WelcomeStep()
                    case .tools: ToolsStep(model: model)
                    case .address: AddressStep(model: model)
                    case .test: TestStep(model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 36)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack {
                if let back = Step(rawValue: step.rawValue - 1) { Button("Back") { move(to: back) } }
                Spacer()
                StepDots(current: step.rawValue, count: Step.allCases.count)
                Spacer()
                if let next = Step(rawValue: step.rawValue + 1) {
                    Button(step == .address && !model.hasAddress ? "Skip for now" : "Continue") { move(to: next) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") {
                        model.settings.finishedSetup = true
                        finish()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            .padding(18)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .frostedWindow()
        .problemAlert($model.problem)
    }

    private func move(to new: Step) { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { step = new } }
}

private struct StepDots: View {
    var current: Int
    var count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(index <= current ? AnyShapeStyle(Color.lamp) : AnyShapeStyle(.quaternary)).frame(width: 22, height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

private struct StepTitle: View {
    var title: LocalizedStringKey
    var text: LocalizedStringKey

    init(_ title: LocalizedStringKey, _ text: LocalizedStringKey) { (self.title, self.text) = (title, text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Color.note).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 14)
    }
}

private struct WelcomeStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Chevrons().padding(.bottom, 24)
            StepTitle(
                "Walk away from your agents",
                "When one of your coding agents has a question or finishes, your phone tells you. The menu bar shows who's waiting.")
            points
        }
        .frame(minHeight: 400)
    }

    private var points: some View {
        VStack(alignment: .leading, spacing: 20) {
            point("terminal", "All your tools in one place", "Claude Code, Codex, Antigravity and Copilot.")
            point("iphone.radiowaves.left.and.right", "Through Teams, which you already have", "No new app on your phone and no account to make.")
            point("hand.raised", "Private from the start", "A message says which tool needs you. Never what you asked, and never your code.")
        }
    }

    private func point(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 32).accessibilityHidden(true)
            Explained(title, text)
        }
    }
}

/// The app's mark, lighting up once.
private struct Chevrons: View {
    @State private var lit = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: "chevron.right")
                    .font(.system(size: 72, weight: .black, design: .rounded))
                    .foregroundStyle(index < lit ? AnyShapeStyle(Color.lamp.gradient) : AnyShapeStyle(.quaternary))
            }
        }
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return lit = 3 }
            for count in 1...3 {
                try? await Task.sleep(for: .milliseconds(260))
                withAnimation(.easeOut(duration: 0.25)) { lit = count }
            }
        }
    }
}

private struct ToolsStep: View {
    var model: AppModel
    @State private var shown: Tool?

    private var found: [Tool] { Tool.allCases.filter { (model.hookStates[$0] ?? .notFound) != .notFound } }

    var body: some View {
        StepTitle(
            "Connect your tools",
            "Each tool tells Turn Signal through its own hooks. Your own hooks stay as they are, and each file is backed up first.")
        if found.isEmpty {
            ContentUnavailableView(
                "No tools found", systemImage: "terminal",
                description: Text("Install one, then press Look again. You can also do this later in Settings."))
        }
        VStack(spacing: 10) {
            ForEach(found, id: \.self) { tool in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ToolBadge(tool: tool)
                        Text(tool.displayName).font(.headline)
                        Spacer()
                        Button(shown == tool ? "Hide lines" : "See the lines") { shown = shown == tool ? nil : tool }
                            .buttonStyle(.link)
                        if model.hookStates[tool] == .connected {
                            StatusPill(text: "Connected", symbol: "checkmark", color: .finished)
                        } else {
                            Button("Connect") { model.connect(tool) }.buttonStyle(.borderedProminent)
                        }
                    }
                    if tool == .codex, model.hookStates[tool] == .connected {
                        Text("One more step in Codex: type **/hooks** and trust Turn Signal. Codex asks this of every new hook.")
                            .font(.subheadline)
                            .foregroundStyle(Color.note)
                    }
                    if shown == tool { HookLines(file: model.hookFile(of: tool), text: model.preview(of: tool)) }
                }
                .padding(14)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 16))
            }
        }
        Button("Look again", systemImage: "arrow.clockwise") { model.checkHealth() }
            .buttonStyle(.link)
            .padding(.top, 10)
    }
}

private struct AddressStep: View {
    var model: AppModel

    var body: some View {
        StepTitle("Add your Teams address", "Teams can give a chat its own address. What's sent there shows up as a message, and your phone rings.")
        if model.hasAddress {
            StatusPill(text: "Address saved", symbol: "key.fill", color: .finished).padding(.bottom, 12)
        }
        AddressField { model.setAddress($0) }.padding(.bottom, 20)
        Text("How to make one").font(.headline).padding(.bottom, 6)
        TeamsSteps()
    }
}

private struct TestStep: View {
    var model: AppModel
    @State private var didSend = false
    @State private var didRing: Bool?

    var body: some View {
        StepTitle("Try it", "Lock your phone, put it down, and send yourself a test.")
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Button("Send a test") {
                    model.sendTest()
                    (didSend, didRing) = (true, nil)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.hasAddress)
                if model.hasAddress { DeliveryLine(outbox: model.outbox) } else { Text("Add an address first.").foregroundStyle(Color.note) }
            }
            if didSend, model.outbox.count == 0, model.outbox.refusal == nil {
                HStack {
                    Text("Did your phone ring?").font(.headline)
                    Button("Yes") { didRing = true }
                    Button("No") { didRing = false }
                }
            }
            if didRing == true {
                Label("You're set. Go get a coffee.", systemImage: "checkmark.circle.fill").foregroundStyle(Color.finished)
            } else if didRing == false {
                VStack(alignment: .leading, spacing: 12) { PhoneChecklist() }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("What your phone shows when an agent needs you").font(.subheadline).foregroundStyle(Color.note)
                PhonePreview(text: Wording.example(model.settings.detail))
            }
            Divider()
            Toggle(isOn: Binding(get: { model.isOpenAtLogin }, set: { model.setOpenAtLogin($0) })) {
                Explained("Open Turn Signal at login", "So alerts work after a restart.")
            }
        }
    }
}
