import Foundation
import Testing
import RMJCore

private let studio = "gamerina-studio:latest"
private let runner = "gh-runner-lexito:2.338.2"
private let custom = "FROM alpine:3.20\nRUN echo user\n"
private let bundled = "FROM node:22\nRUN echo shipped\n"

private struct DockerfileFixture {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var user: URL { home.appendingPathComponent("images") }
    var shipped: URL { home.appendingPathComponent("Support/box/images") }

    init() throws {
        let node = shipped.appendingPathComponent("node")
        try FileManager.default.createDirectory(at: node, withIntermediateDirectories: true)
        try Data(bundled.utf8).write(to: node.appendingPathComponent("Dockerfile"))
    }

    func remove() { try? FileManager.default.removeItem(at: home) }

    func setup(_ image: String, shell: DockerfileShell) async throws -> DestinationSetup.Report {
        let json = """
        {"enabled":true,"peer_id":"fixture","ssh_alias":"fixture","tenant":"fixture",
         "roles":["rx"],"home":"/home/fixture","max_jobs":2,"memory_budget":"4g","requires":[]}
        """
        let config = try JSONDecoder().decode(DestinationConfig.self, from: Data(json.utf8))
        let setup = DestinationSetup(shell: shell, name: "fixture", config: config, stack: nil,
            images: shipped, userImages: user, neededImages: [image, runner], tokens: [:],
            registrationWait: .zero, settle: { _ in })
        let report = await setup.run()
        #expect(!report.steps.contains { $0.name.contains(runner) })
        return report
    }
}

private actor DockerfileShell: OpsShell {
    private(set) var builds: [(command: String, input: Data?)] = []
    let studioPresent: Bool

    init(studioPresent: Bool = false) { self.studioPresent = studioPresent }

    func run(_ script: String, input: Data?, timeout: Duration) async throws -> ProcessOutput {
        var text = ""
        if script.contains("docker info") {
            text = "docker-ok\nrsync-ok"
        } else if script.contains("docker images") {
            if studioPresent {
                text = script.contains("{{.Repository}}:{{.Tag}}")
                    ? studio : "gamerina-studio\tlatest\ttoday\tnow"
            }
        } else if script.contains("docker image inspect") {
            if studioPresent {
                text = "\(studio) \(RunnerImages.fingerprint(Data(custom.utf8)))\n"
            }
        } else if script.hasPrefix("docker build ") {
            builds.append((script, input))
        } else if !script.contains("docker run") {
            Issue.record("Unexpected Setup command: \(script)")
        }
        return ProcessOutput(status: 0, stdout: Data(text.utf8), stderr: "")
    }

    func sync(directory: URL, to remote: String) async throws {
        Issue.record("Unexpected runner sync")
    }
}

struct ImageDockerfilesAcceptanceTests {
    @Test func directoryNamesKeepDistinctImagesSeparate() throws {
        #expect(ImageDockerfiles.directoryName("rx-node") == "node")
        let names = ["registry/team/node:2", "team/node", "team_node", "node", "rx-image-node"]
        var directories: Set<String> = ["node"]
        for name in names {
            #expect(ImageDockerfiles.isImageName(name))
            let directory = try #require(ImageDockerfiles.directoryName(name))
            let inserted = directories.insert(directory).inserted
            #expect(inserted, "Directory collision for \(name)")
        }
    }

    @Test(arguments: ["team node", "team'node", "team\"node", "team..node", "team//node",
                      "team;node", "-node", ".node"])
    func rejectsUnsafeNames(_ name: String) {
        #expect(!ImageDockerfiles.isImageName(name))
        #expect(ImageDockerfiles.directoryName(name) == nil)
    }

    @Test(arguments: ["registry.example.com:5000/team/app:1.2", "team/node:RC1"])
    func acceptsRegistryPortsAndTags(_ name: String) {
        #expect(ImageDockerfiles.isImageName(name))
        #expect(ImageDockerfiles.directoryName(name) != nil)
    }

    @Test(arguments: ["", "RUN echo bad\nFROM alpine", "FROM alpine\nCOPY . /x", "FROM alpine\nADD a b"])
    func rejectsInvalidInstructions(_ text: String) {
        #expect(ImageDockerfiles.problem(with: text) != nil)
    }

    @Test func rejectsOversizeDockerfile() {
        let prefix = "FROM alpine\n#"
        let text = prefix + String(repeating: "a", count: 64 * 1024 + 1 - prefix.utf8.count)
        #expect(ImageDockerfiles.problem(with: text) != nil)
    }

    @Test(arguments: ["ARG BASE=alpine\nFROM $BASE", "# comment\nFROM alpine\n# COPY . /x",
                      "  \t \nFROM alpine", "FROM alpine AS builder\nFROM scratch\nCOPY --from=builder /a /b"])
    func acceptsValidInstructions(_ text: String) {
        #expect(ImageDockerfiles.problem(with: text) == nil)
    }

    @Test func editorPrefersSavedFileThenShippedFileThenStarter() throws {
        let files = try DockerfileFixture()
        defer { files.remove() }
        let image = "rx-node"
        let file = try #require(ImageDockerfiles.userFile(for: image, in: files.user))
        #expect(file.path == files.home.appendingPathComponent("images/node/Dockerfile").path)
        #expect(!ImageDockerfiles.hasUserFile(for: image, in: files.user))
        #expect(ImageDockerfiles.editableText(for: image, user: files.user, shipped: files.shipped) == bundled)
        for name in ["rx-demoanaf", studio, "node"] {
            let starter = ImageDockerfiles.editableText(for: name, user: files.user, shipped: files.shipped)
            #expect(starter.hasPrefix("#"))
            #expect(starter.contains("FROM "))
        }
        try ImageDockerfiles.save(custom, for: image, in: files.user)
        #expect(ImageDockerfiles.hasUserFile(for: image, in: files.user))
        #expect(try Data(contentsOf: file) == Data(custom.utf8))
        #expect(ImageDockerfiles.editableText(for: image, user: files.user, shipped: files.shipped) == custom)
    }

    @Test func invalidSaveNeitherCreatesNorOverwritesAFile() throws {
        let files = try DockerfileFixture()
        defer { files.remove() }
        let file = try #require(ImageDockerfiles.userFile(for: studio, in: files.user))
        let invalid = "FROM alpine\nCOPY . /x\n"
        #expect(throws: (any Error).self) { try ImageDockerfiles.save(invalid, for: studio, in: files.user) }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try ImageDockerfiles.save(custom, for: studio, in: files.user)
        #expect(throws: (any Error).self) { try ImageDockerfiles.save(invalid, for: studio, in: files.user) }
        #expect(try Data(contentsOf: file) == Data(custom.utf8))
    }

    @Test(arguments: ["rx-demoanaf", "rx-node", studio])
    func setupBuildsAbsentImageOnceFromUserBytes(_ image: String) async throws {
        let files = try DockerfileFixture()
        defer { files.remove() }
        try ImageDockerfiles.save(custom, for: image, in: files.user)
        let shell = DockerfileShell()
        let report = try await files.setup(image, shell: shell)
        let step = try #require(report.steps.first { $0.name == image })
        #expect(step.outcome == .changed)
        let builds = await shell.builds
        #expect(builds.count == 1)
        let build = try #require(builds.first)
        #expect(build.command.hasSuffix(" -t \(image) -"))
        #expect(build.input == Data(custom.utf8))
    }

    @Test func setupFailsForAbsentRxImageWithoutDockerfile() async throws {
        let image = "rx-demoanaf"
        let files = try DockerfileFixture()
        defer { files.remove() }
        let shell = DockerfileShell()
        let report = try await files.setup(image, shell: shell)
        let step = try #require(report.steps.first { $0.name == image })
        #expect(step.outcome == .failed)
        #expect(step.detail == "no Dockerfile for rx-demoanaf ships with RMJ")
        #expect(await shell.builds.isEmpty)
    }

    @Test(arguments: [true, false])
    func studioWithoutDockerfileAndRunnerHaveNoSteps(_ present: Bool) async throws {
        let files = try DockerfileFixture()
        defer { files.remove() }
        let shell = DockerfileShell(studioPresent: present)
        let report = try await files.setup(studio, shell: shell)
        #expect(report.steps.map(\.name) == ["prerequisites"])
        #expect(report.isReady)
        #expect(await shell.builds.isEmpty)
    }

    @Test func presentStudioRebuildsOnlyWhenUserDockerfileChanges() async throws {
        let files = try DockerfileFixture()
        defer { files.remove() }
        let shell = DockerfileShell(studioPresent: true)
        try ImageDockerfiles.save(custom, for: studio, in: files.user)
        let first = try await files.setup(studio, shell: shell)
        let step = try #require(first.steps.first { $0.name == studio })
        #expect(step.outcome == .unchanged)
        #expect(step.detail == "image present")
        #expect(await shell.builds.isEmpty)

        let edited = custom + "RUN echo changed\n"
        try ImageDockerfiles.save(edited, for: studio, in: files.user)
        let second = try await files.setup(studio, shell: shell)
        #expect(second.steps.first { $0.name == studio }?.outcome == .changed)
        let builds = await shell.builds
        #expect(builds.count == 1)
        let build = try #require(builds.first)
        #expect(build.command.hasSuffix(" -t \(studio) -"))
        #expect(build.input == Data(edited.utf8))
    }

    @Test(arguments: [true, false])
    func cardRequiresLatestForUntaggedImagesAndAReadableProbe(_ readable: Bool) async throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/tailnet/running.json").path
        let state = await TailnetState.read(environment: ["RMJ_TAILSCALE_FIXTURE": path], now: runNow)
        let routed = ["rx-a", "rx-b:1", "c"]
        let target = DestinationTarget(alias: "ai-eu-1", peerID: "n-ai-acme-1", requires: [], images: routed)
        let probe = await DestinationProbe(transport: DockerfileProbe(readable: readable))
            .probe(target, tailnet: state, now: state.readAt)
        try #require(probe.availability.isAvailable)
        if readable {
            try #require(probe.images.value == ["rx-a:latest", "rx-b:1", "c:2"])
        } else {
            try #require(probe.images.value == nil)
        }
        var input = try #require(DemoShots.snapshot().destinations.first)
        input.availability = probe.availability
        input.probe = probe
        input.routedImages = routed
        input.managedImages = routed
        let card = DestinationCardPresentation(input, now: probe.probedAt)
        #expect(card.absentImages == (readable ? ["c"] : []))
        #expect(card.buildableImages == routed)

        input.routedImages = ["c"]
        input.managedImages = []
        let unmanaged = DestinationCardPresentation(input, now: probe.probedAt)
        #expect(unmanaged.absentImages.isEmpty)
        #expect(unmanaged.buildableImages == ["c"])
    }
}

private struct DockerfileProbe: RemoteTransport {
    let readable: Bool

    func run(address: String, alias: String, script: String, timeout: Duration) async throws -> ProcessOutput {
        let output = """
        @@docker rc=0
        27.3.1
        @@rsync rc=0
        rsync version 3.2.7
        @@images rc=\(readable ? "0\nrx-a:latest\nrx-b:1\nc:2" : "1")
        @@containers rc=0
        @@nproc rc=0
        24
        @@mem rc=0
        32768
        @@load rc=0
        1.25
        @@boot rc=0
        boot-first
        @@uptime rc=0
        3600
        @@clock rc=0
        1793102400250000000
        @@end
        """
        return ProcessOutput(status: 0, stdout: Data(output.utf8), stderr: "")
    }
}
