import Foundation
import Testing

@testable import TurnSignalCore

@Suite struct AddressTests {
    @Test(arguments: [
        "https://prod-1.westus.logic.azure.com:443/workflows/x/triggers/manual/paths/invoke?api-version=1&sig=made-up",
        "  https://x.12.environment.api.powerplatform.com/powerautomate/automations/direct/workflows/x?sig=made-up\n",
        "https://example.webhook.office.com/webhookb2/x",
    ]) func accepts(_ text: String) throws { _ = try TeamsDestination(address: text) }

    @Test(arguments: [
        ("", TeamsDestination.AddressProblem.empty),
        ("hello there", .notAnAddress),
        ("http://prod-1.westus.logic.azure.com/x?sig=a", .notSecure),
        ("https://logic.azure.com.example.com/x?sig=a", .unknownHost),
        ("https://fakelogic.azure.com/x?sig=a", .unknownHost),
        ("https://a@prod-1.westus.logic.azure.com/x?sig=a", .unknownHost),
        ("https://prod-1.westus.logic.azure.com/x?api-version=1", .cutOff),
    ]) func refuses(_ text: String, _ problem: TeamsDestination.AddressProblem) {
        #expect(throws: problem) { _ = try TeamsDestination(address: text) }
    }
}

@Suite struct TeamsTests {
    @Test func sendsACardTeamsCanRead() async throws {
        let teams = StandIn()
        defer { teams.stop() }
        #expect(await TeamsDestination(unchecked: teams.url).send("Codex needs you") == .delivered)
        let body = try #require(teams.bodies.first)
        let object = try #require(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let attachment = try #require((object["attachments"] as? [[String: Any]])?.first)
        let card = try #require(attachment["content"] as? [String: Any])
        #expect(object["type"] as? String == "message")
        #expect(attachment["contentType"] as? String == "application/vnd.microsoft.card.adaptive")
        #expect(((card["body"] as? [[String: Any]])?.first)?["text"] as? String == "Codex needs you")
    }

    @Test(arguments: [
        (200, DeliveryResult.delivered), (202, .delivered), (400, .refused(status: 400)), (401, .refused(status: 401)),
        (404, .refused(status: 404)), (410, .refused(status: 410)), (302, .refused(status: 302)),
        (408, .tryLater(after: nil)), (500, .tryLater(after: nil)), (503, .tryLater(after: nil)),
    ]) func readsTheAnswer(_ status: Int, _ expected: DeliveryResult) async {
        let teams = StandIn([.init(status: status, headers: status == 302 ? ["Location": "http://127.0.0.1:9/"] : [:])])
        defer { teams.stop() }
        #expect(await TeamsDestination(unchecked: teams.url).send("x") == expected)
        #expect(teams.bodies.count == 1)
    }

    @Test func waitsAsLongAsTeamsAsks() async {
        let teams = StandIn([.init(status: 429, headers: ["Retry-After": "42"])])
        defer { teams.stop() }
        #expect(await TeamsDestination(unchecked: teams.url).send("x") == .tryLater(after: 42))
    }

    @Test func nobodyHomeMeansLater() async {
        let teams = StandIn()
        teams.stop()
        #expect(await TeamsDestination(unchecked: teams.url, timeout: 3).send("x") == .tryLater(after: nil))
    }
}

@Suite struct OutboxTests {
    func alert(_ tool: Tool = .codex, _ event: AlertEvent = .finished, at date: Date = start) -> Alert {
        Alert(purpose: .news, items: [.init(entry: UUID(), key: .init(tool: tool, session: "a"), event: event)], created: date)
    }

    @Test func backsOffFurtherEachTime() {
        var outbox = Outbox()
        var now = start
        outbox.add(alert(), now: now)
        var waits: [Double] = []
        for _ in 0..<6 {
            let sent = outbox.next(now: now) { $0 }.alert!
            _ = outbox.finish(sent.id, .tryLater(after: nil), now: now)
            waits.append(outbox.nextCheck()!.timeIntervalSince(now))
            #expect(outbox.next(now: now) { $0 }.alert == nil)
            now = outbox.nextCheck()!
        }
        #expect(waits == [5, 15, 60, 300, 300, 300])
    }

    @Test func aRefusedAddressStopsEverythingUntilItChanges() {
        var outbox = Outbox()
        outbox.add(alert(), now: start)
        let sent = outbox.next(now: start) { $0 }.alert!
        _ = outbox.finish(sent.id, .refused(status: 404), now: start)
        #expect(outbox.refusal == 404 && outbox.nextCheck() == nil)
        #expect(outbox.next(now: start + 9999) { $0 }.alert == nil)
        outbox.addressChanged(start + 10_000)
        #expect(outbox.next(now: start + 10_000) { $0 }.alert != nil)
    }

    @Test func whatPiledUpGoesAsOne() {
        var outbox = Outbox()
        outbox.add(alert(.codex, .needsYou), now: start)
        outbox.add(alert(.copilot), now: start)
        outbox.add(alert(.codex, .needsYou), now: start)
        let sent = outbox.next(now: start) { $0 }.alert!
        #expect(Wording.text(for: sent, detail: .toolOnly) == "Codex needs you. 1 other finished")
        #expect(outbox.finish(sent.id, .delivered, now: start) && outbox.count == 0)
    }

    @Test func staysUnderTheLimit() {
        var outbox = Outbox()
        for index in 0..<25 {
            outbox.add(alert(at: start + Double(index)), now: start + Double(index))
            if let sent = outbox.next(now: start + Double(index), filter: { $0 }).alert {
                _ = outbox.finish(sent.id, .delivered, now: start + Double(index))
            }
        }
        #expect(outbox.count == 5)
        #expect(outbox.nextCheck() == start + 301)
    }

    @Test func aCrashWhileSendingGivesOneMoreTry() {
        var outbox = Outbox()
        outbox.add(alert(), now: start)
        _ = outbox.next(now: start) { $0 }
        outbox.recover()
        #expect(outbox.next(now: start) { $0 }.alert != nil)
        outbox.recover()
        #expect(outbox.count == 0)
    }
}

@Suite struct CenterTests {
    func signal(_ kind: SignalKind, _ tool: Tool = .codex, at date: Date = start) -> Signal {
        Signal(tool: tool, kind: kind, session: "a", date: date)
    }

    @Test func fromHookToTeamsAndBackToHistory() async throws {
        let home = TemporaryHome(), teams = StandIn()
        defer { teams.stop() }
        let call = HookCall(folder: home.folder, now: start)
        _ = call.run(
            arguments: ["codex", "PermissionRequest"],
            input: Data(#"{"session_id":"s1","turn_id":"t1","cwd":"/Users/me/secret-place/map-tiles","tool_input":{"command":"rm secret"}}"#.utf8),
            environment: [:])
        let center = Center(folder: home.folder, destination: TeamsDestination(unchecked: teams.url), calendar: utc)
        let update = await center.update(now: start + 1, presence: away)
        #expect(update.sounds == [.needsYou])
        await center.deliver { start + 1 }
        #expect(teams.bodies.count == 1)
        #expect(!teams.bodies[0].contains("secret") && !teams.bodies[0].contains("map-tiles"))
        #expect(await center.engine.state.history.map(\.outcome) == [.sent])
        #expect(Spool(folder: home.folder).pending().isEmpty)
        let saved = home.read(".turnsignal/state.json")!
        #expect(!saved.contains("secret") && !saved.contains("sig="))
    }

    @Test func offlineThenOnlineSendsWhatStillMatters() async throws {
        let home = TemporaryHome(), phone = Recorder([.tryLater(after: nil)])
        let center = Center(folder: home.folder, destination: phone, calendar: utc)
        let spool = Spool(folder: home.folder)
        try spool.add(signal(.needsYou(.question), .codex))
        try spool.add(signal(.finished, .copilot))
        _ = await center.update(now: start, presence: away)
        await center.deliver { start }
        try spool.add(signal(.resumed, .codex, at: start + 60))
        _ = await center.update(now: start + 60, presence: away)
        await center.networkReturned(now: start + 61)
        await center.deliver { start + 61 }
        #expect(await phone.texts == ["Codex needs you. 1 other finished", "Copilot finished"])
    }

    @Test func aClosedAppLosesNothing() async throws {
        let home = TemporaryHome(), phone = Recorder()
        try Spool(folder: home.folder).add(signal(.needsYou(.question)))
        do {
            let center = Center(folder: home.folder, destination: nil, calendar: utc)
            _ = await center.update(now: start + 5, presence: away)
        }
        let center = Center(folder: home.folder, destination: phone, calendar: utc)
        await center.deliver { start + 30 }
        #expect(await phone.texts == ["Codex needs you"])
    }

    @Test func theAppSeesWhoWaitsAndWhenTheMessageGoes() async throws {
        let home = TemporaryHome(), spool = Spool(folder: home.folder)
        let center = Center(folder: home.folder, destination: Recorder(), calendar: utc)
        try spool.add(signal(.needsYou(.question), .codex))
        try spool.add(signal(.finished, .copilot))
        _ = await center.update(now: start + 5, presence: atTheMac)
        let seen = await center.snapshot(now: start + 5, presence: atTheMac)
        #expect(seen.waiting.map(\.id.tool) == [.codex] && seen.done.map(\.id.tool) == [.copilot])
        #expect(seen.messageDates.values.sorted() == [start + 20])
        #expect(seen.pausedUntil == nil && !seen.isQuiet)
    }

    @Test func aTestGoesEvenWhenPaused() async {
        let phone = Recorder(), home = TemporaryHome()
        let center = Center(folder: home.folder, destination: phone, calendar: utc)
        await center.perform { $0.pause(until: .distantFuture) }
        await center.sendTest(now: start)
        await center.deliver { start }
        #expect(await phone.texts.count == 1)
    }

    @Test func settingsKeepWhatTheyCan() throws {
        let home = TemporaryHome(), saved = Saved(folder: home.folder)
        var settings = Settings()
        settings.graceSeconds = 30
        try saved.save(settings)
        #expect(saved.settings() == settings)
        home.write(#"{"graceSeconds": 45, "detail": "everything", "unknown": 1, "quietHours": {"isOn": true}, "tools": {"codex": {"finished": false}}}"#, to: ".turnsignal/settings.json")
        let read = saved.settings()
        #expect(read.graceSeconds == 45 && read.detail == .toolOnly && read.quietHours.isOn && read.quietHours.start == 1320)
        #expect(!read.settings(for: .codex).finished && read.settings(for: .codex).needsYou && read.settings(for: .copilot).finished)
        home.write("not json", to: ".turnsignal/settings.json")
        #expect(saved.settings() == Settings())
    }
}
