import Foundation
import Testing

@testable import TurnSignalCore

@Suite struct HealthTests {
    func facts(
        helper: Bool = true, codex: HealthFacts.ToolFacts = .init(state: .connected, lastHeard: start), address: Bool = true,
        outbox: Outbox = Outbox(), login: HealthFacts.LoginItem = .on
    ) -> HealthFacts {
        HealthFacts(helperIsCurrent: helper, tools: [.codex: codex], hasAddress: address, outbox: outbox, loginItem: login)
    }

    func line(_ id: String, _ facts: HealthFacts, after seconds: Double = 0) throws -> HealthCheck {
        try #require(Health.checks(facts, now: start.addingTimeInterval(seconds)).first { $0.id == id })
    }

    @Test func allIsWell() {
        var outbox = Outbox()
        outbox.lastDelivery = start
        let checks = Health.checks(facts(outbox: outbox), now: start)
        #expect(checks.allSatisfy { $0.status == .good })
        #expect(Health.summary(checks) == "Everything works")
    }

    @Test func everyProblemHasAWayForward() throws {
        let file = URL(filePath: "/Users/someone/.codex/hooks.json")
        #expect(try line("helper", facts(helper: false)).fix == .installHelper)
        #expect(try line("codex", facts(codex: .init(state: .needsRepair))).fix == .repair(.codex))
        #expect(try line("codex", facts(codex: .init(state: .notConnected))).fix == .connect(.codex))
        #expect(try line("codex", facts(codex: .init(state: .unreadable(file: file, line: 7)))).fix == .showFile(file))
        #expect(try line("teams", facts(address: false)).fix == .setAddress)
        #expect(try line("login", facts(login: .needsApproval)).fix == .openLoginItems)
    }

    @Test func aPolicyIsNamedAndNotWorkedAround() throws {
        let policy = HookBlock.policy(URL(filePath: "/etc/codex/requirements.toml"))
        let check = try line("codex", facts(codex: .init(state: .connected, blocks: [policy], lastHeard: start)))
        #expect(check.status == .problem)
        #expect(check.fix == nil)
        #expect(check.detail.contains("manages this Mac"))
    }

    @Test func codexAsksToBeTrusted() throws {
        #expect(try line("codex", facts(codex: .init(state: .connected))).detail.contains("/hooks"))
    }

    @Test func aRefusedAddress() throws {
        var outbox = Outbox()
        outbox.refusal = 401
        outbox.lastDelivery = start
        let check = try line("teams", facts(outbox: outbox))
        #expect(check.status == .problem)
        #expect(check.detail.contains("401"))
    }

    @Test func aFailureCountsOnlyUntilTheNextSuccess() throws {
        var outbox = Outbox()
        outbox.lastFailure = start
        #expect(try line("teams", facts(outbox: outbox)).status == .note)
        outbox.lastDelivery = start.addingTimeInterval(5)
        #expect(try line("teams", facts(outbox: outbox), after: 120).detail == "Last message accepted 1 min ago")
    }

    @Test func theReportHoldsNothingPrivate() {
        let secret = URL(filePath: "/Users/someone/secret-project/hooks.json")
        let text = Health.report(
            facts(codex: .init(state: .unreadable(file: secret, line: 3))), system: "macOS 26.1", now: start)
        #expect(text.contains("line 3"))
        #expect(!text.contains("secret-project"))
        #expect(!text.contains("someone"))
    }

    @Test(arguments: [
        (#"{"tag_name":"v0.2.0"}"#, "0.2.0"), (#"{"tag_name":"0.1.0"}"#, nil), (#"{"tag_name":"v0.0.9"}"#, nil),
        (#"{"tag_name":"v9.0.0","prerelease":true}"#, nil), ("not json", nil), (#"{"tag_name":"latest"}"#, nil),
    ] as [(String, String?)])
    func updates(answer: String, newer: String?) {
        #expect(UpdateCheck.newerVersion(in: Data(answer.utf8), than: "0.1.0") == newer)
    }

    @Test func thePanelKnowsWhenAMessageGoes() throws {
        var scene = Scene()
        scene.happens(.needsYou(.question))
        let key = try #require(scene.engine.waiting.first?.id)
        #expect(scene.engine.messageDate(for: key, now: scene.now, presence: atTheMac) == start.addingTimeInterval(20))
        scene.engine.pause(until: .distantFuture)
        #expect(scene.engine.messageDate(for: key, now: scene.now, presence: atTheMac) == nil)
        scene.engine.resume()
        scene.wait(21)
        #expect(scene.engine.messageDate(for: key, now: scene.now, presence: atTheMac) == nil)
    }
}
