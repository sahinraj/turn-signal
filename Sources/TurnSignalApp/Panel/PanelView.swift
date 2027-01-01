import SwiftUI
import TurnSignalCore

/// What drops down from the menu bar: who's waiting first, then everyone else.
struct PanelView: View {
    static let width: CGFloat = 348

    var model: AppModel
    var close: () -> Void
    var show: (Page) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlassGroup(spacing: 10) {
            VStack(spacing: 10) {
                PanelHeader(
                    count: model.waiting.count, longest: model.waiting.first?.since, pausedUntil: model.pausedUntil,
                    runningCount: model.running.count)
                if model.hasProblem {
                    ProblemCard(summary: Health.summary(model.checks)) { show(.health) }
                }
                ForEach(model.waiting) { session in
                    WaitingCard(
                        session: session, messageDate: model.messageDates[session.id], canOpen: model.canOpen(session),
                        open: {
                            close()
                            model.open(session)
                        },
                        dismiss: { model.dismiss(session) })
                }
                if !model.running.isEmpty || !model.done.isEmpty {
                    OtherSessions(
                        running: model.running, done: model.done,
                        open: {
                            close()
                            model.open($0)
                        },
                        clear: { model.clearDone() })
                }
                PanelFooter(
                    isPaused: model.pausedUntil != nil, pause: { model.pauseForAnHour() }, resume: { model.resume() },
                    show: show)
            }
        }
        .frame(width: Self.width - 24)
        .padding(12)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: model.waiting)
    }
}

private struct PanelHeader: View {
    var count: Int
    var longest: Date?
    var pausedUntil: Date?
    var runningCount: Int

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if count > 0 {
                    Circle().fill(LinearGradient(
                        colors: [Color(light: 0xFFC35C, dark: 0xFFC35C), Color(light: 0xFF8A1F, dark: 0xFF8A1F)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(count, format: .number)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .foregroundStyle(Color(light: 0x351A00, dark: 0x351A00))
                        .contentTransition(.numericText())
                } else {
                    Circle().fill(.quaternary)
                    Image(systemName: pausedUntil == nil ? "checkmark" : "pause.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(pausedUntil == nil ? Color.finished : .note)
                }
            }
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                subtitle.font(.subheadline).foregroundStyle(Color.note)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        switch count {
        case 0: "Nobody is waiting"
        case 1: "1 agent needs you"
        default: "\(count) agents need you"
        }
    }

    @ViewBuilder private var subtitle: some View {
        if let pausedUntil {
            if pausedUntil == .distantFuture {
                Text("Paused until you turn it on")
            } else {
                Text("Paused until \(pausedUntil, format: .dateTime.weekday().hour().minute())")
            }
        } else if let longest {
            HStack(spacing: 4) {
                Text("Longest wait")
                Elapsed(since: longest)
            }
        } else {
            Text(runningCount == 0 ? "No agents running" : runningCount == 1 ? "1 agent running" : "\(runningCount) agents running")
        }
    }
}

private struct ProblemCard: View {
    var summary: String
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                Label(summary, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.failed)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.note).accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassCard(tint: .failed, isInteractive: true)
        .accessibilityHint("Opens Health")
    }
}

private struct WaitingCard: View {
    var session: Session
    var messageDate: Date?
    var canOpen: Bool
    var open: () -> Void
    var dismiss: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 11) {
            Button(action: open) {
                HStack(spacing: 11) {
                    ToolBadge(tool: session.tool)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.tool.displayName).font(.body.weight(.semibold))
                        HStack(spacing: 4) {
                            Text(reason).foregroundStyle(Color.needsYou).fontWeight(.medium)
                            if let folder = session.folder {
                                Text("in \(folder)").foregroundStyle(Color.note).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .font(.subheadline)
                        if let messageDate { Countdown(to: messageDate) }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Not disabled, which would fade the name of someone who's waiting.
            .allowsHitTesting(canOpen)
            .help(canOpen ? "Show the window it's in" : "")

            if isHovering {
                Button("Done", systemImage: "checkmark.circle", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.title3)
                    .foregroundStyle(Color.note)
                    .help("Take it off the list")
            } else {
                Elapsed(since: session.since).font(.subheadline.weight(.medium)).foregroundStyle(Color.needsYou)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .glassCard(tint: .lamp, isInteractive: true)
        .onHover { isHovering = $0 }
        .contextMenu {
            if canOpen { Button("Show its window", action: open) }
            Button("Done, take it off the list", action: dismiss)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if canOpen { open() } }
        .accessibilityAction(named: "Done, take it off the list", dismiss)
    }

    private var reason: String {
        switch session.reason {
        case .permission: "Permission"
        case .question: "Question"
        case .attention, nil: "Waiting"
        }
    }

    private var spoken: String {
        let place = session.folder.map { ", in \($0)" } ?? ""
        let why =
            switch session.reason {
            case .permission: "needs permission"
            case .question: "has a question"
            case .attention, nil: "needs you"
            }
        let wait = Duration.seconds(max(0, Date().timeIntervalSince(session.since))).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 1))
        return "\(session.tool.displayName)\(place), \(why), waiting \(wait)"
    }
}

/// "Messages you in 12 sec", until it does.
private struct Countdown: View {
    var to: Date
    init(to date: Date) { to = date }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = to.timeIntervalSince(context.date)
            if left > 0 {
                Text("Messages you in \(Elapsed.text(left.rounded(.up)))")
                    .font(.caption)
                    .foregroundStyle(Color.note)
                    .monospacedDigit()
            }
        }
    }
}

private struct OtherSessions: View {
    var running: [Session]
    var done: [Session]
    var open: (Session) -> Void
    var clear: () -> Void

    /// Enough to recognize, not so many that the panel runs off the screen.
    private static let limit = 6

    var body: some View {
        VStack(spacing: 2) {
            ForEach((running + done).prefix(Self.limit)) { session in
                OtherRow(session: session) { open(session) }
            }
            HStack {
                let hidden = running.count + done.count - Self.limit
                if hidden > 0 { Text("and \(hidden) more").foregroundStyle(Color.note) }
                Spacer()
                if !done.isEmpty { Button("Clear finished", action: clear).buttonStyle(.link) }
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.top, 4)
        }
        .padding(8)
        .padding(.bottom, 4)
        .glassCard()
    }
}

private struct OtherRow: View {
    var session: Session
    var open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                symbol.frame(width: 18)
                Text(session.tool.displayName).fontWeight(.medium)
                if let folder = session.folder {
                    Text(folder).foregroundStyle(Color.note).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Text(state)
                    Elapsed(since: session.since)
                }
                .foregroundStyle(Color.note)
                .fixedSize()
            }
            .font(.subheadline)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(isHovering ? 0.07 : 0), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(session.tool.displayName)\(session.folder.map { ", in \($0)" } ?? ""), \(spokenState)")
    }

    private var state: LocalizedStringKey {
        switch session.status {
        case .running: "running"
        case .waiting: "waiting"
        case .finished: "finished"
        case .failed: "error"
        }
    }

    private var spokenState: String {
        switch session.status {
        case .running: "running"
        case .waiting: "waiting"
        case .finished: "finished"
        case .failed: "stopped on an error"
        }
    }

    @ViewBuilder private var symbol: some View {
        switch session.status {
        case .running, .waiting: Image(systemName: "circle.dotted").foregroundStyle(Color.note)
        case .finished: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.finished)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(Color.failed)
        }
    }
}

private struct PanelFooter: View {
    var isPaused: Bool
    var pause: () -> Void
    var resume: () -> Void
    var show: (Page) -> Void

    var body: some View {
        HStack(spacing: 4) {
            FooterButton(title: isPaused ? "Turn on" : "Pause 1 hour", symbol: isPaused ? "play.fill" : "pause.fill",
                action: isPaused ? resume : pause)
            FooterButton(title: "History", symbol: "clock") { show(.history) }
            FooterButton(title: "Settings", symbol: "gearshape") { show(.general) }
        }
        .padding(6)
        .glassCard()
    }
}

private struct FooterButton: View {
    var title: LocalizedStringKey
    var symbol: String
    var action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(Color.primary.opacity(isHovering ? 0.08 : 0), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
