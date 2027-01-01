import Foundation
import Testing

@testable import TurnSignalCore

@Suite struct EngineTests {
    @Test func lockedMacSendsAtOnce() {
        var scene = Scene()
        scene.person(away)
        scene.happens(.needsYou(.question))
        #expect(scene.messages == ["Codex needs you"])
    }

    @Test func atTheMacItWaitsFirst() {
        var scene = Scene()
        scene.happens(.needsYou(.question))
        #expect(scene.sent.isEmpty)
        #expect(scene.sounds == [.needsYou])
        scene.wait(19)
        #expect(scene.sent.isEmpty)
        scene.wait(2)
        #expect(scene.messages == ["Codex needs you"])
    }

    @Test(arguments: [SignalKind.resumed, .started, .finished, .interrupted, .ended])
    func answeringInTimeSendsNoRequest(_ kind: SignalKind) {
        var scene = Scene()
        scene.happens(.needsYou(.permission))
        scene.wait(10)
        scene.happens(kind)
        scene.wait(3600)
        #expect(!scene.messages.contains("Codex needs you"))
        #expect(scene.engine.state.history.first?.outcome == .answered)
        #expect(scene.engine.waiting.isEmpty)
    }

    @Test func lockingTellsWhoIsWaiting() {
        var scene = Scene()
        scene.happens(.needsYou(.question), .codex)
        scene.happens(.needsYou(.permission), .claudeCode)
        scene.person(away)
        #expect(scene.messages == ["2 agents need you: Claude Code, Codex"])
    }

    @Test func lockingWithFollowMeOffKeepsTheWait() {
        var scene = Scene { $0.followMe = false }
        scene.happens(.needsYou(.question))
        scene.person(away)
        #expect(scene.sent.isEmpty)
        scene.wait(21)
        #expect(scene.sent.count == 1)
    }

    @Test func remindsThreeTimesThenStops() {
        var scene = Scene()
        scene.person(away)
        scene.happens(.needsYou(.question))
        scene.wait(3 * 3600)
        #expect(scene.messages == ["Codex needs you"] + Array(repeating: "Codex still needs you", count: 3))
    }

    @Test func manyAtOnceBecomeTwoMessagesAtMost() {
        var scene = Scene { $0.shortTaskSeconds = 0 }
        scene.person(away)
        for name in ["a", "b", "c", "d", "e"] {
            scene.happens(.finished, .claudeCode, session: name)
            scene.wait(1)
        }
        scene.wait(60)
        #expect(scene.messages == ["Claude Code finished", "4 agents finished: Claude Code (4)"])
    }

    @Test func groupingCanBeTurnedOff() {
        var scene = Scene { $0.groupSeconds = 0 }
        scene.person(away)
        for name in ["a", "b", "c"] { scene.happens(.finished, session: name) }
        #expect(scene.sent.count == 3)
    }

    @Test func pausingHoldsAndThenSumsUp() {
        var scene = Scene()
        scene.engine.pause(until: start.addingTimeInterval(3600))
        scene.person(away)
        scene.happens(.needsYou(.question), .codex)
        scene.happens(.finished, .copilot)
        scene.happens(.needsYou(.question), .antigravity)
        scene.wait(600)
        scene.happens(.resumed, .antigravity)
        scene.wait(2000)
        #expect(scene.sent.isEmpty && scene.sounds.isEmpty)
        scene.wait(1100)
        #expect(scene.messages == ["Codex needs you. 1 other finished"])
    }

    @Test func quietHoursHoldUntilMorning() {
        // `start` is 08:00 UTC on a Friday.
        var scene = Scene {
            $0.quietHours.isOn = true
            $0.quietHours.start = 7 * 60
            $0.quietHours.end = 9 * 60
        }
        scene.person(away)
        scene.happens(.needsYou(.question))
        scene.wait(3500)
        #expect(scene.sent.isEmpty)
        scene.wait(200)
        #expect(scene.sent.count == 1)
    }

    @Test func onlyWhenAwayKeepsQuietAtTheMac() {
        var scene = Scene { $0.sendRule = .whenAway }
        scene.happens(.finished, .copilot)
        scene.happens(.needsYou(.question))
        scene.wait(600)
        #expect(scene.sent.isEmpty)
        #expect(scene.engine.state.history.first?.outcome == .atTheMac)
        scene.person(away)
        #expect(scene.messages == ["Codex needs you"])
    }

    @Test func shortTasksAreSkipped() {
        var scene = Scene()
        scene.person(away)
        scene.happens(.started)
        scene.wait(30)
        scene.happens(.finished)
        scene.happens(.started)
        scene.wait(90)
        scene.happens(.finished)
        #expect(scene.messages == ["Codex finished"])
        #expect(scene.engine.state.history.map(\.outcome).first == .shortTask)
    }

    /// Antigravity never says when it starts, so a short task can't be told from a long one.
    @Test func withoutAStartEveryFinishIsSent() {
        var scene = Scene()
        scene.person(away)
        scene.happens(.finished, .antigravity)
        #expect(scene.messages == ["Antigravity finished"])
    }

    @Test func shortTasksThatFailStillCount() {
        var scene = Scene()
        scene.person(away)
        scene.happens(.started)
        scene.happens(.failed, .codex)
        #expect(scene.messages == ["Codex stopped on an error"])
    }

    @Test func theSameEventTwiceIsOneAlert() {
        var scene = Scene { $0.groupSeconds = 0 }
        scene.person(away)
        scene.happens(.needsYou(.attention))
        scene.happens(.needsYou(.question))
        scene.happens(.finished, turn: "1")
        scene.wait(60)
        scene.happens(.finished, turn: "1")
        #expect(scene.messages == ["Codex needs you", "Codex finished"])
    }

    @Test func aLateSignalCannotUndoANewerOne() {
        var scene = Scene()
        scene.happens(.started)
        scene.wait(5)
        scene.happens(.needsYou(.question))
        scene.happens(.resumed, ago: 3)
        #expect(scene.engine.waiting.count == 1)
    }

    @Test func oldNewsChangesTheListOnly() {
        var scene = Scene()
        scene.person(away)
        scene.happens(.needsYou(.question), ago: 3 * 3600)
        #expect(scene.engine.waiting.count == 1)
        #expect(scene.sent.isEmpty)
        #expect(scene.engine.state.history.first?.outcome == .expired)
    }

    @Test func aSwitchedOffEventStaysOnTheMac() {
        var scene = Scene { $0.tools["codex"]!.finished = false }
        scene.person(away)
        scene.happens(.finished)
        #expect(scene.sent.isEmpty && scene.sounds.isEmpty && scene.engine.done.count == 1)
    }

    @Test func aKilledAgentStopsWaiting() {
        var engine = Engine(calendar: utc)
        let signal = Signal(tool: .codex, kind: .needsYou(.question), session: "a", date: start, process: 4242)
        _ = engine.handle(signal, now: start, presence: atTheMac)
        _ = engine.tick(now: start + 15, presence: atTheMac, isRunning: { _ in true })
        #expect(engine.waiting.count == 1)
        _ = engine.tick(now: start + 45, presence: atTheMac, isRunning: { _ in false })
        #expect(engine.waiting.isEmpty)
    }

    /// A short-lived shell between the tool and the helper would look like a dead agent.
    @Test func aProcessNeverSeenAliveProvesNothing() {
        var engine = Engine(calendar: utc)
        let signal = Signal(tool: .codex, kind: .needsYou(.question), session: "a", date: start, process: 4242)
        _ = engine.handle(signal, now: start, presence: atTheMac)
        _ = engine.tick(now: start + 45, presence: atTheMac, isRunning: { _ in false })
        #expect(engine.waiting.count == 1)
    }

    @Test func endingAfterFinishingKeepsTheNews() {
        var scene = Scene()
        scene.happens(.finished)
        scene.happens(.ended)
        scene.wait(30)
        #expect(scene.messages == ["Codex finished"])
    }

    @Test func historyAndStateSurviveARestart() throws {
        var scene = Scene()
        scene.happens(.needsYou(.question))
        let data = try Spool.encoder.encode(scene.engine.state)
        scene.engine = Engine(state: try Spool.decoder.decode(Engine.State.self, from: data), calendar: utc)
        scene.wait(25)
        #expect(scene.sent.count == 1)
    }

    @Test func quietHoursAcrossMidnight() {
        var hours = QuietHours()
        hours.isOn = true
        hours.days = [6]  // Friday night into Saturday
        let friday = utc.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        // 9, 10 and 11 PM on Friday, then 6 AM, 7 AM and 10 PM on Saturday.
        let hoursLater: [TimeInterval] = [21, 22, 23, 30, 31, 46]
        let results = hoursLater.map { later in
            hours.contains(friday.addingTimeInterval(later * 3600), calendar: utc)
        }
        #expect(results == [false, true, true, true, false, false])
    }
}

@Suite struct WordingTests {
    func alert(_ items: [(Tool, AlertEvent, WaitReason?, String?)], _ purpose: Alert.Purpose = .news) -> Alert {
        Alert(
            purpose: purpose,
            items: items.enumerated().map {
                .init(entry: UUID(), key: .init(tool: $1.0, session: "\($0)"), event: $1.1, reason: $1.2, folder: $1.3)
            }, created: start)
    }

    @Test func eachLevelSaysOnlyWhatItShould() {
        let one = alert([(.codex, .needsYou, .permission, "map-tiles")])
        #expect(Detail.allCases.map { Wording.text(for: one, detail: $0) } == [
            "Codex needs you", "Codex needs you: permission", "Codex needs you: permission in map-tiles",
        ])
    }

    @Test func aFolderNameCannotCarryFormattingOrLinks() {
        let one = alert([(.codex, .finished, nil, "[x](https://a.example)<at>all</at>")])
        #expect(Wording.text(for: one, detail: .reasonAndFolder) == "Codex finished in xhttpsa.exampleatallat")
    }

    @Test func mixedAlertsLeadWithWhoIsWaiting() {
        let three = alert([(.copilot, .finished, nil, nil), (.codex, .needsYou, nil, nil), (.antigravity, .failed, nil, nil)])
        #expect(Wording.text(for: three, detail: .toolOnly) == "Codex needs you. 2 others finished or stopped")
    }
}
