import SwiftUI
import TurnSignalCore

/// Two letters on a color, one per tool. Not the tools' own logos, which aren't ours to use.
struct ToolBadge: View {
    var tool: Tool
    var size: CGFloat = 30

    var body: some View {
        Text(verbatim: letters)
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: .circle)
            .accessibilityHidden(true)
    }

    private var letters: String {
        switch tool {
        case .claudeCode: "Cl"
        case .codex: "Cx"
        case .antigravity: "An"
        case .copilot: "Co"
        }
    }

    private var color: Color {
        switch tool {
        case .claudeCode: Color(light: 0x8F4A32, dark: 0x8F4A32)
        case .codex: Color(light: 0x2F4B4A, dark: 0x3C5F5D)
        case .antigravity: Color(light: 0x2D609A, dark: 0x2D609A)
        case .copilot: Color(light: 0x56702F, dark: 0x56702F)
        }
    }
}

/// How long something has lasted, in one short unit. It keeps itself up to date.
struct Elapsed: View {
    var since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            Text(Self.text(context.date.timeIntervalSince(since))).monospacedDigit()
        }
    }

    static func text(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 1,
                fractionalPart: .hide(rounded: .down)))
    }
}

/// A word in a capsule. The icon says the same thing as the color.
struct StatusPill: View {
    var text: String
    var symbol: String
    var color: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: .capsule)
        .fixedSize()
    }
}

extension HealthCheck.Status {
    var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .note: "info.circle"
        case .problem: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .good: .finished
        case .note: .note
        case .problem: .failed
        }
    }
}

extension HistoryEntry {
    var title: String {
        switch event {
        case .needsYou: "\(tool.displayName) needs you"
        case .finished: "\(tool.displayName) finished"
        case .failed: "\(tool.displayName) stopped on an error"
        }
    }

    var outcomeText: String {
        switch outcome {
        case .waiting: "Waiting to send"
        case .sent: "Sent"
        case .answered: "You got there first"
        case .shortTask: "Short task, skipped"
        case .atTheMac: "You were at the Mac"
        case .switchedOff: "Switched off"
        case .expired: "Too old to send"
        }
    }

    var outcomeSymbol: String {
        switch outcome {
        case .waiting: "clock"
        case .sent: "paperplane.fill"
        case .answered: "hand.thumbsup"
        case .shortTask: "hare"
        case .atTheMac: "desktopcomputer"
        case .switchedOff: "bell.slash"
        case .expired: "hourglass"
        }
    }
}
