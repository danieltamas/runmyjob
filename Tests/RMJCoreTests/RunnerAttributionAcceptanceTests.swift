import Foundation
import Testing
@testable import RMJCore

struct RunnerAttributionAcceptanceTests {
    @Test(arguments: ["a", "Runner_01.box-a", String(repeating: "x", count: 100)])
    func threeFieldSightingKeepsRunner(runner: String) throws {
        let sightings = try parseSightings("acme/atlas 46020620866 \(runner)")
        let sighting = try #require(sightings.first)
        #expect(sightings.count == 1)
        #expect(sighting.repo == "acme/atlas")
        #expect(sighting.runID == 46_020_620_866)
        #expect(sighting.runner == runner)
    }

    @Test func twoFieldSightingHasNoRunner() throws {
        let sightings = try parseSightings("acme/atlas 46020620866")
        let sighting = try #require(sightings.first)
        #expect(sightings.count == 1)
        #expect(sighting.repo == "acme/atlas")
        #expect(sighting.runID == 46_020_620_866)
        #expect(sighting.runner == nil)
    }

    @Test(arguments: ["x;y", "x/y", String(repeating: "x", count: 101), "runner extra"])
    func invalidRunnerOrExtraFieldDropsWholeLine(suffix: String) throws {
        let sightings = try parseSightings("acme/atlas 1 \(suffix)\nacme/valid 2 runner-ok")
        #expect(sightings.map(\.repo) == ["acme/valid"])
        #expect(sightings.map(\.runID) == [2])
        #expect(sightings.map(\.runner) == ["runner-ok"])
    }

    @Test func runnerStepReadsConfigInOneDockerExecAndScriptStaysReadOnly() throws {
        let script = DestinationProbe.streamScript(requires: [], images: [], interval: 10,
                                                   heavyEvery: 6, rareEvery: 30)
        let steps = script.components(separatedBy: "\n").filter { $0.contains("@@runnerjobs rc=") }
        #expect(steps.count == 1)
        let step = try #require(steps.first)
        #expect(step.contains(".runner"))
        #expect(step.contains("agentName"))
        #expect(step.components(separatedBy: "docker exec").count - 1 == 1)
        var stripped = script
        for allowed in ["2>&1", "2>/dev/null", ">/dev/null"] {
            stripped = stripped.replacingOccurrences(of: allowed, with: "")
        }
        #expect(!stripped.contains(" -l"))
        #expect(!stripped.contains(">"))
    }

    @Test(arguments: ["ACME/ATLAS", "OrG:AcMe"])
    func coveredSightingAttributesSettledRowAndRegistersRunner(target: String) async throws {
        let f = try U5Fixture(); defer { f.remove() }
        let poller = f.poller(rules: try rules(targets: [target]))
        let before = try await insertRow(f, repo: "AcMe/AtLaS")
        let events = try await f.ledger.events(before.id)
        // The sighting is a runner-to-box claim, not a filter on the stored run ID.
        let sightings = try parseSightings("aCmE/aTlAs 999 runner-a")
        await poller.noteRunners(sightings, destination: "box")

        let after = try await f.row()
        #expect(after.destination == "box")
        #expect(after.location == "box")
        var expectedInfo = try #require(GitHubJobInfo.decode(before.github))
        expectedInfo.destination = "box"
        #expect(GitHubJobInfo.decode(after.github) == expectedInfo)
        var restored = after
        restored.destination = before.destination
        restored.location = before.location
        restored.github = before.github
        #expect(restored == before)
        #expect(try await f.ledger.events(before.id) == events)
        let registrations = try await f.ledger.database.query(
            "SELECT destination, runner, status, busy FROM runner_registration")
        #expect(registrations.count == 1)
        #expect(registrations.first?["destination"]?.textValue == "box")
        #expect(registrations.first?["runner"]?.textValue == "runner-a")
        #expect(registrations.first?["status"]?.textValue == "online")
        #expect(registrations.first?["busy"]?.intValue == 1)
        #expect(await f.api.recorded().isEmpty)
    }

    @Test func repeatedSightingUpsertsExistingRegistrationAsOnlineAndBusy() async throws {
        let f = try U5Fixture(); defer { f.remove() }
        let poller = f.poller(rules: try rules(targets: [f.repo]))
        try await f.ledger.database.execute("""
            INSERT INTO runner_registration (destination, runner, first_seen, last_seen, status, busy)
            VALUES (?, ?, ?, ?, ?, ?)
            """, [.text("box"), .text("runner-a"), .int(1), .int(1), .text("offline"), .int(0)])
        let sightings = try parseSightings("acme/atlas 1 runner-a")
        await poller.noteRunners(sightings, destination: "box")
        await poller.noteRunners(sightings, destination: "box")
        let registrations = try await f.ledger.database.query("SELECT * FROM runner_registration")
        #expect(registrations.count == 1)
        #expect(registrations.first?["destination"]?.textValue == "box")
        #expect(registrations.first?["runner"]?.textValue == "runner-a")
        #expect(registrations.first?["status"]?.textValue == "online")
        #expect(registrations.first?["busy"]?.intValue == 1)
    }

    @Test(arguments: ["acme/uncovered 1 runner-a", "outsider/repo 1 runner-a", "acme/atlas 1"])
    func uncoveredRepoOrMissingRunnerChangesNothing(line: String) async throws {
        let f = try U5Fixture(); defer { f.remove() }
        var configured = try rules(targets: [f.repo])
        configured.destinations["other"] = configured.destinations["box"]
        configured.destinations["other"]?.runnerTargets = ["org:outsider"]
        let poller = f.poller(rules: configured)
        let repo = String(try #require(line.split(separator: " ").first))
        let before = try await insertRow(f, repo: repo)
        let events = try await f.ledger.events(before.id)
        await poller.noteRunners(try parseSightings(line), destination: "box")
        #expect(try await f.row() == before)
        #expect(try await f.ledger.events(before.id) == events)
        #expect(try await f.ledger.database.query("SELECT * FROM runner_registration").isEmpty)
        #expect(await f.api.recorded().isEmpty)
    }

    @Test func unknownDestinationChangesNothing() async throws {
        let f = try U5Fixture(); defer { f.remove() }
        let poller = f.poller(rules: try rules(targets: ["org:acme"]))
        let before = try await insertRow(f)
        await poller.noteRunners(try parseSightings("acme/atlas 1 runner-a"), destination: "missing")
        #expect(try await f.row() == before)
        #expect(try await f.ledger.database.query("SELECT * FROM runner_registration").isEmpty)
    }

    @Test func attributionRequiresMatchingRunnerRepoGitHubIDAndNullDestination() async throws {
        let f = try U5Fixture(); defer { f.remove() }
        let poller = f.poller(rules: try rules(targets: ["org:acme"]))
        let rows = [
            try await insertRow(f, runner: "runner-b"),
            try await insertRow(f, id: "gh-11-1", runner: "RUNNER-A"),
            try await insertRow(f, id: "gh-12-1", repo: "acme/other"),
            try await insertRow(f, id: "rx-13"),
            try await insertRow(f, id: "gh-14-1", location: "other", destination: "other")
        ]
        await poller.noteRunners(try parseSightings("acme/atlas 1 runner-a"), destination: "box")
        for before in rows {
            #expect(try await f.ledger.job(before.id) == before)
        }
        let registrations = try await f.ledger.database.query("SELECT runner FROM runner_registration")
        #expect(registrations.count == 1)
        #expect(registrations.first?["runner"]?.textValue == "runner-a")
    }

    @Test func attributionPreservesLocationUnlessItWasSelfHosted() async throws {
        let f = try U5Fixture(); defer { f.remove() }
        let poller = f.poller(rules: try rules(targets: [f.repo]))
        _ = try await insertRow(f, location: "github-hosted")
        await poller.noteRunners(try parseSightings("acme/atlas 1 runner-a"), destination: "box")
        let row = try await f.row()
        #expect(row.destination == "box")
        #expect(row.location == "github-hosted")
        #expect(try await f.info().destination == "box")
    }

    @Test func laterPollUsesSightingWhenGitHubRunnerListIsEmpty() async throws {
        let f = try U5Fixture(); defer { f.remove() }
        let configured = try rules(targets: [f.repo])
        await f.poller(rules: configured).noteRunners(
            try parseSightings("acme/atlas 1 runner-a"), destination: "box")
        #expect(try await f.ledger.jobs().isEmpty)
        var job = f.job(status: "in_progress", conclusion: nil)
        job.runnerName = "runner-a"
        await f.api.set(f.repo, runs: [f.run(status: "in_progress")], jobs: [job])
        let runnersPath = "/repos/\(f.repo)/actions/runners"
        await f.api.register(runnersPath, [])

        // A fresh poller must find the durable registration without an in-memory sighting.
        _ = try await f.poller(rules: configured).poll(repo: f.repo)
        let row = try await f.row()
        #expect(row.destination == "box")
        #expect(row.location == "box")
        #expect(try await f.info().destination == "box")
        #expect(await f.api.recorded().contains { $0.path == runnersPath })
    }

    @Test func runnerRegisteredOnTwoDestinationsStaysUnattributedOnLaterPoll() async throws {
        let f = try U5Fixture(); defer { f.remove() }
        var configured = try rules(targets: [f.repo])
        configured.destinations["other"] = configured.destinations["box"]
        let poller = f.poller(rules: configured)
        let sightings = try parseSightings("acme/atlas 1 runner-a")
        await poller.noteRunners(sightings, destination: "box")
        await poller.noteRunners(sightings, destination: "other")
        let registrations = try await f.ledger.database.query(
            "SELECT destination FROM runner_registration WHERE runner = ? ORDER BY destination", [.text("runner-a")])
        #expect(registrations.compactMap { $0["destination"]?.textValue } == ["box", "other"])
        var job = f.job(status: "in_progress", conclusion: nil)
        job.runnerName = "runner-a"
        await f.api.set(f.repo, runs: [f.run(status: "in_progress")], jobs: [job])
        await f.api.register("/repos/\(f.repo)/actions/runners", [])
        _ = try await poller.poll(repo: f.repo)
        let row = try await f.row()
        #expect(row.destination == nil)
        #expect(row.location == "self-hosted")
        #expect(try await f.info().destination == nil)
    }

    private func parseSightings(_ lines: String) throws -> [RunnerJobSighting] {
        let section = "@@runnerjobs rc=0\n\(lines)\n"
        let frame = probeFrame.replacingOccurrences(of: "@@end", with: section + "@@end")
        let result = try #require(DestinationProbe.parse(frame, address: "100.64.0.10",
            probedAt: Date(timeIntervalSince1970: 1_793_102_400), callSeconds: 0))
        return try #require(result.runnerJobs)
    }

    private func rules(targets: [String]) throws -> Rules {
        let json = #"{"destinations":{"box":{"enabled":true,"peer_id":"peer","ssh_alias":"box","tenant":"acme","roles":["github"],"home":"/home/runner","max_jobs":2,"memory_budget":"4g"}},"tenants":{},"rules":[]}"#
        var rules = try JSONDecoder().decode(Rules.self, from: Data(json.utf8))
        rules.destinations["box"]?.runnerTargets = targets
        return rules
    }

    private func insertRow(_ f: U5Fixture, id: String = "gh-10-1", repo: String = "acme/atlas",
                           runner: String = "runner-a", location: String = "self-hosted",
                           destination: String? = nil) async throws -> JobRecord {
        var job = f.job()
        job.runnerName = runner
        job.startedAt = f.clock.now().addingTimeInterval(-50)
        job.completedAt = f.clock.now().addingTimeInterval(-10)
        var info = GitHubMapping.info(repo: repo, run: f.run(), job: job, observation: nil, parent: nil)
        info.destination = destination
        var row = JobRecord(id: id, repo: repo, command: "CI / check", location: location,
                            destination: destination, state: .done, queuedAt: f.clock.now().addingTimeInterval(-60))
        row.startedAt = job.startedAt
        row.endedAt = job.completedAt
        row.exitCode = 0
        row.github = try #require(info.json)
        try await f.ledger.insert(row)
        return try #require(try await f.ledger.job(id))
    }
}
