import Foundation
import Testing
@testable import RMJCore

private actor ImageExtrasSaveBarrier {
    private var first: CheckedContinuation<Void, Never>?

    func wait() async {
        if let first {
            self.first = nil
            first.resume()
        } else {
            await withCheckedContinuation { first = $0 }
        }
    }
}

// Destination shape follows RequiresManifestAcceptanceTests; no live box is needed.
private func imageExtrasRulesData(requires: [String] = ["rx-node:uv"],
                                  install: [String: String] = [:], unknownKey: Bool = false) throws -> Data {
    var destination: [String: Any] = [
        "enabled": true, "peer_id": "fixture-peer", "ssh_alias": "fixture",
        "tenant": "fixture", "roles": [], "home": "/home/fixture",
        "max_jobs": 2, "memory_budget": "4g", "requires": requires, "install": install
    ]
    if unknownKey { destination["unexpected_image_key"] = true }
    var other = destination
    other["peer_id"] = "other-peer"
    other["requires"] = ["rx-rust:zip"]
    other["install"] = ["rx-rust:zip": "apt-get install -y zip"]
    return try JSONSerialization.data(withJSONObject: [
        "destinations": ["fixture-box": destination, "other-box": other],
        "tenants": ["fixture": ["owners": ["fixture"]]],
        "rules": [["name": "fixture route", "match": ["tenant": ["fixture"]],
                   "to": ["fixture-box", "other-box", "local"], "image": "rx-node"]]
    ])
}

private func imageExtrasConfig(_ requires: [String], install: [String: String] = [:]) throws -> DestinationConfig {
    // Decode directly so duplicate entries and unusable lines can exercise in-code callers.
    let rules = try JSONDecoder().decode(Rules.self, from: imageExtrasRulesData(requires: requires, install: install))
    return try #require(rules.destinations["fixture-box"])
}

private func withImageExtrasStore(_ body: (RulesStore, Rules) throws -> Void) throws {
    let directory = try attachTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let home = RMJHome(environment: ["RMJ_HOME": directory.path])
    try home.prepare()
    let store = RulesStore(home: home)
    let original = try RulesValidation.parse(imageExtrasRulesData(
        requires: ["jq"], install: ["jq": "apt-get install -y jq"]))
    guard case .valid(_, let fingerprint) = store.load() else {
        Issue.record("Expected a fresh temporary rules home")
        throw CocoaError(.fileReadCorruptFile)
    }
    try store.save(original, expected: fingerprint)
    #expect(store.load().rules == original)
    try body(store, original)
}

private func expectImageExtrasNoWrite(_ store: RulesStore, operation: () -> Bool) throws {
    let bytes = try Data(contentsOf: store.url)
    let attributes = try FileManager.default.attributesOfItem(atPath: store.url.path)
    #expect(!operation())
    #expect(try Data(contentsOf: store.url) == bytes)
    let after = try FileManager.default.attributesOfItem(atPath: store.url.path)
    // An atomic rewrite with identical bytes is still a write.
    #expect(after[.systemFileNumber] as? NSNumber == attributes[.systemFileNumber] as? NSNumber)
    #expect(after[.modificationDate] as? Date == attributes[.modificationDate] as? Date)
}

struct ImageExtrasAcceptanceTests {
    @Test func requirementsParsePlainAndScopedPrograms() throws {
        let plain = try #require(DestinationConfig.requirement("uv"))
        #expect(plain.image == nil)
        #expect(plain.program == "uv")
        let scoped = try #require(DestinationConfig.requirement("rx-node:uv"))
        #expect(scoped.image == "rx-node")
        #expect(scoped.program == "uv")
    }

    @Test(arguments: ["rx-node:", ":uv", "a:b:c", "u v", ""])
    func malformedRequirementsAreRejected(_ entry: String) {
        #expect(DestinationConfig.requirement(entry) == nil)
    }

    @Test func requiredProgramsRespectImageScopeAndAppearOnce() {
        let requires = ["jq", "rx-node:uv", "rx-rust:zip"]
        for entries in [requires, requires + requires + ["rx-node:jq", "rx-rust:jq"]] {
            let node = BuildEnvironments.required(in: "rx-node", requires: entries)
            let rust = BuildEnvironments.required(in: "rx-rust", requires: entries)
            #expect(node.contains("uv"))
            #expect(!node.contains("zip"))
            #expect(rust.contains("zip"))
            #expect(!rust.contains("uv"))
            for programs in [node, rust] {
                #expect(programs.contains("jq"))
                #expect(programs.count == Set(programs).count)
            }
        }
    }

    @Test func scopedInstallOverrideIsValidRules() throws {
        let rules = try RulesValidation.parse(imageExtrasRulesData(install: ["rx-node:uv": "pip3 install uv"]))
        #expect(rules.destinations["fixture-box"]?.requires == ["rx-node:uv"])
        #expect(rules.destinations["fixture-box"]?.install == ["rx-node:uv": "pip3 install uv"])
    }

    @Test(arguments: ["rx-node:", ":uv", "a:b:c", "u v", ""])
    func installKeysMustBeRequirements(_ key: String) throws {
        let data = try imageExtrasRulesData(install: [key: "pip3 install uv"])
        #expect(throws: RulesError.self) { try RulesValidation.parse(data) }
    }

    @Test(arguments: ["", "   ", "pip3 install uv\nRUN echo injected", "echo caf\u{00e9}",
                      "pip3 install uv \\", "pip3 install uv \\   ",
                      String(repeating: "a", count: 501)])
    func unusableInstallLinesAreRejected(_ line: String) throws {
        #expect(!ImageRecipes.isInstallLine(line))
        let data = try imageExtrasRulesData(install: ["rx-node:uv": line])
        #expect(throws: RulesError.self) { try RulesValidation.parse(data) }
    }

    @Test func installLineAt500CharactersIsValid() throws {
        let line = String(repeating: "a", count: 500)
        #expect(ImageRecipes.isInstallLine(line))
        let rules = try RulesValidation.parse(imageExtrasRulesData(install: ["rx-node:uv": line]))
        #expect(rules.destinations["fixture-box"]?.install?["rx-node:uv"] == line)
    }

    @Test func backslashInsideInstallLineIsValid() throws {
        let line = "echo escaped\\ space && pip3 install uv"
        #expect(ImageRecipes.isInstallLine(line))
        let rules = try RulesValidation.parse(imageExtrasRulesData(install: ["rx-node:uv": line]))
        #expect(rules.destinations["fixture-box"]?.install?["rx-node:uv"] == line)
    }

    @Test func unknownDestinationKeyIsStillRejected() throws {
        let data = try imageExtrasRulesData(install: ["rx-node:uv": "pip3 install uv"], unknownKey: true)
        #expect(throws: RulesError.self) { try RulesValidation.parse(data) }
    }

    @Test(arguments: ["rx-node", "rx-claude", "rx-codex", "rx-rust", "rx-go", "rx-python"])
    func builtInRecipesRespectImageSupport(_ image: String) throws {
        for program in ["pnpm", "yarn", "bun"] {
            let recipe = ImageRecipes.recipe(for: program, image: image)
            if ["rx-node", "rx-claude", "rx-codex"].contains(image) {
                let line = try #require(recipe)
                #expect(ImageRecipes.isInstallLine(line))
                if program != "bun" { #expect(line.contains("corepack")) }
            } else {
                #expect(recipe == nil)
            }
        }
        for program in ["uv", "jq"] {
            let line = try #require(ImageRecipes.recipe(for: program, image: image))
            #expect(!line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!line.contains("\n"))
            #expect(ImageRecipes.isInstallLine(line))
            if program == "jq" {
                #expect(line.contains("apt-get install"))
                #expect(line.split(separator: " ").contains("jq"))
            }
        }
        #expect(ImageRecipes.recipe(for: "rmj-unknown-program", image: image) == nil)
    }

    @Test func extrasRespectRecipeImageSupport() throws {
        let rust = ImageRecipes.extras(for: "rx-rust", config: try imageExtrasConfig(["rx-rust:pnpm"]))
        #expect(rust.found.isEmpty)
        #expect(rust.unknown == ["rx-rust:pnpm"])
        let node = ImageRecipes.extras(for: "rx-node", config: try imageExtrasConfig(["pnpm"]))
        let recipe = try #require(ImageRecipes.recipe(for: "pnpm", image: "rx-node"))
        #expect(node.found == [ImageRecipes.Extra(program: "pnpm", run: recipe)])
        #expect(node.unknown.isEmpty)
    }

    @Test func extrasExcludeShippedProgramsAndOtherImageScopes() throws {
        let config = try imageExtrasConfig(["node", "rx-node:node", "rx-rust:zip"],
            install: ["node": "echo must-not-install-node", "rx-rust:zip": "echo must-not-install-zip"])
        let extras = ImageRecipes.extras(for: "rx-node", config: config)
        #expect(extras.found.isEmpty)
        #expect(extras.unknown.isEmpty)
    }

    @Test func destinationInstallLineWinsOverRecipe() throws {
        let config = try imageExtrasConfig(["rx-node:uv"], install: ["rx-node:uv": "pip3 install uv"])
        let extras = ImageRecipes.extras(for: "rx-node", config: config)
        #expect(extras.found == [ImageRecipes.Extra(program: "uv", run: "pip3 install uv")])
        #expect(extras.unknown.isEmpty)
    }

    @Test func programsWithoutRecipeOrOverrideAreUnknownAndDuplicatesCollapse() throws {
        let config = try imageExtrasConfig(["uv", "uv", "rx-node:uv", "rmj-unknown-program", "rmj-unknown-program"])
        let extras = ImageRecipes.extras(for: "rx-node", config: config)
        #expect(extras.found.map(\.program) == ["uv"])
        #expect(extras.unknown == ["rmj-unknown-program"])
    }

    @Test func installLineCanProvideAnOtherwiseUnknownProgram() throws {
        let config = try imageExtrasConfig(["rmj-unknown-program"],
            install: ["rmj-unknown-program": "install /opt/tool /usr/local/bin/rmj-unknown-program"])
        let extras = ImageRecipes.extras(for: "rx-node", config: config)
        #expect(extras.found == [ImageRecipes.Extra(program: "rmj-unknown-program",
            run: "install /opt/tool /usr/local/bin/rmj-unknown-program")])
        #expect(extras.unknown.isEmpty)
    }

    @Test(arguments: ["", "pip3 install uv\nUSER nobody", "echo caf\u{00e9}",
                      "pip3 install uv \\", "pip3 install uv \\   ", String(repeating: "a", count: 501)])
    func unusableOverrideFallsBackToRecipe(_ line: String) throws {
        let config = try imageExtrasConfig(["rx-node:uv"], install: ["rx-node:uv": line])
        let extras = ImageRecipes.extras(for: "rx-node", config: config)
        let recipe = try #require(ImageRecipes.recipe(for: "uv", image: "rx-node"))
        #expect(extras.found == [ImageRecipes.Extra(program: "uv", run: recipe)])
        #expect(extras.unknown.isEmpty)
    }

    @Test(arguments: ["", "FROM debian\nUSER builder", "FROM debian\nUSER builder\n"])
    func noExtrasPreserveDockerfileBytes(_ text: String) {
        let input = Data(text.utf8)
        #expect(ImageRecipes.apply(input, extras: []) == input)
    }

    @Test(arguments: [false, true])
    func appendedExtrasRunAsRootThenRestoreLastUser(trailingNewline: Bool) {
        let text = "FROM debian\nUSER first\nRUN echo original\nUSER builder:builders" + (trailingNewline ? "\n" : "")
        let input = Data(text.utf8)
        let extras = [ImageRecipes.Extra(program: "uv", run: "pip3 install uv"),
                      ImageRecipes.Extra(program: "zip", run: "apt-get install -y zip")]
        let output = ImageRecipes.apply(input, extras: extras)
        #expect(output.starts(with: input))
        let appended = String(decoding: output.dropFirst(input.count), as: UTF8.self)
        let instructions = appended.split(separator: "\n").filter { !$0.hasPrefix("#") }
        #expect(instructions == ["USER root", "RUN pip3 install uv", "RUN apt-get install -y zip", "USER builder:builders"])
        #expect(ImageRecipes.apply(input, extras: extras) == output)
    }

    @Test func dockerfileWithoutUserOnlyAppendsRunInstructions() {
        let input = Data("FROM debian\nRUN echo original\n".utf8)
        let extras = [ImageRecipes.Extra(program: "uv", run: "pip3 install uv"),
                      ImageRecipes.Extra(program: "zip", run: "apt-get install -y zip")]
        let output = ImageRecipes.apply(input, extras: extras)
        #expect(output.starts(with: input))
        let appended = String(decoding: output.dropFirst(input.count), as: UTF8.self)
        #expect(appended.split(separator: "\n").filter { !$0.hasPrefix("#") }
            == ["RUN pip3 install uv", "RUN apt-get install -y zip"])
        #expect(ImageRecipes.apply(input, extras: extras) == output)
    }

    @Test func recorderAddsScopedRequirementOnceAndPreservesAllOtherRules() throws {
        try withImageExtrasStore { store, original in
            #expect(MissingProgramRecorder.record(program: "uv", image: "rx-node", destination: "fixture-box",
                                                 peerID: "fixture-peer", store: store))
            var expected = original
            expected.destinations["fixture-box"]?.requires = ["jq", "rx-node:uv"]
            #expect(try RulesValidation.parse(Data(contentsOf: store.url)) == expected)
            #expect(store.load().rules == expected)
            try expectImageExtrasNoWrite(store) {
                MissingProgramRecorder.record(program: "uv", image: "rx-node", destination: "fixture-box",
                                              peerID: "fixture-peer", store: store)
            }
        }
    }

    @Test(arguments: [
        ("uv", "custom-image", "fixture-box"),
        ("node", "rx-node", "fixture-box"),
        ("uv", "rx-node", "unknown-box"),
        ("uv;echo", "rx-node", "fixture-box")
    ])
    func recorderRejectsUnsupportedRequestsWithoutWriting(_ program: String, _ image: String, _ destination: String) throws {
        try withImageExtrasStore { store, original in
            try expectImageExtrasNoWrite(store) {
                MissingProgramRecorder.record(program: program, image: image, destination: destination,
                                              peerID: "fixture-peer", store: store)
            }
            #expect(store.load().rules == original)
        }
    }

    @Test func recorderRejectsMismatchedPeerWithoutWriting() throws {
        try withImageExtrasStore { store, original in
            try expectImageExtrasNoWrite(store) {
                MissingProgramRecorder.record(program: "uv", image: "rx-node", destination: "fixture-box",
                                              peerID: "other-peer", store: store)
            }
            #expect(store.load().rules == original)
            #expect(MissingProgramRecorder.record(program: "uv", image: "rx-node", destination: "fixture-box",
                                                 peerID: "fixture-peer", store: store))
            var expected = original
            expected.destinations["fixture-box"]?.requires = ["jq", "rx-node:uv"]
            #expect(store.load().rules == expected)
        }
    }

    @Test func recorderDoesNotOverwriteInvalidRules() throws {
        try withImageExtrasStore { store, _ in
            try Data("{broken".utf8).write(to: store.url)
            #expect(store.load().invalidReason != nil)
            try expectImageExtrasNoWrite(store) {
                MissingProgramRecorder.record(program: "uv", image: "rx-node", destination: "fixture-box",
                                              peerID: "fixture-peer", store: store)
            }
        }
    }

    @Test func concurrentRulesSavesAllowExactlyOneChange() async throws {
        let directory = try attachTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = RMJHome(environment: ["RMJ_HOME": directory.path])
        try home.prepare()
        let store = RulesStore(home: home)
        let initial = try imageExtrasRulesData(requires: ["jq"])
        let original = try RulesValidation.parse(initial)
        var first = original
        first.destinations["fixture-box"]?.requires = ["jq", "rx-node:uv"]
        var second = original
        second.destinations["other-box"]?.requires = ["rx-rust:zip", "rx-rust:uv"]
        let candidates = [first, second]

        for round in 0..<20 {
            try initial.write(to: store.url)
            guard case .valid(_, let fingerprint) = store.load() else {
                Issue.record("Reset rules must load in round \(round)")
                return
            }
            let barrier = ImageExtrasSaveBarrier()
            let outcomes = try await withThrowingTaskGroup(of: (Int, Bool).self) { group in
                for (index, candidate) in candidates.enumerated() {
                    group.addTask {
                        await barrier.wait()
                        do {
                            try store.save(candidate, expected: fingerprint)
                            return (index, true)
                        } catch RulesStore.Failure.changedExternally {
                            return (index, false)
                        }
                    }
                }
                var results: [(Int, Bool)] = []
                for try await result in group { results.append(result) }
                return results
            }
            #expect(outcomes.filter { $0.1 }.count == 1, "Round \(round)")
            #expect(outcomes.filter { !$0.1 }.count == 1, "Round \(round)")
            let winner = try #require(outcomes.first { $0.1 }?.0)
            let disk = try RulesValidation.parse(Data(contentsOf: store.url))
            #expect(disk == candidates[winner], "Only the successful edit persists in round \(round)")
            #expect(store.load().rules == candidates[winner])
        }
    }

    @Test func destinationImagesIncludeProfilesAndDirectImagesSortedWithoutDuplicates() throws {
        let directory = try attachTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = RMJHome(environment: ["RMJ_HOME": directory.path])
        try home.prepare()
        let profileDirectory = home.url.appendingPathComponent("profiles")
        try FileManager.default.createDirectory(at: profileDirectory, withIntermediateDirectories: true)
        for (name, image) in [("rust", "rx-rust"), ("node", "rx-node"), ("python", "rx-python")] {
            let data = try JSONSerialization.data(withJSONObject: ["image": image])
            try data.write(to: profileDirectory.appendingPathComponent("\(name).json"))
        }
        let profiles = ProfileStore(home: home)
        var rules = try RulesValidation.parse(imageExtrasRulesData())
        let template = try #require(rules.rules.first)
        rules.rules = [
            ("rust profile", "fixture-box", nil, "rust"),
            ("node direct", "fixture-box", "rx-node", nil),
            ("node profile duplicate", "fixture-box", nil, "node"),
            ("node direct duplicate", "fixture-box", "rx-node", nil),
            ("other profile", "other-box", nil, "python"),
            ("other direct", "other-box", "rx-go", nil)
        ].map { (name: String, destination: String, image: String?, profile: String?) in
            var rule = template
            rule.name = name
            rule.to = [destination, "local"]
            rule.image = image
            rule.profile = profile
            return rule
        }
        try RulesValidation.validate(rules, profileExists: profiles.exists)
        #expect(rules.images(for: "fixture-box", profiles: profiles) == ["rx-node", "rx-rust"])
        #expect(rules.images(for: "other-box", profiles: profiles) == ["rx-go", "rx-python"])
        #expect(rules.images(for: "unknown-box", profiles: profiles).isEmpty)
    }

    @Test func execWatchFindsMissingProgram() {
        let watch = ExecNotFoundWatch()
        watch.add(Data("/work/.rmj/exec: 3: exec: pnpm: not found\n".utf8))
        #expect(watch.found == "pnpm")
    }

    @Test func execWatchFindsMatchBeforeLargeSuffixInSameChunk() {
        let watch = ExecNotFoundWatch()
        let line = "/work/.rmj/exec: 3: exec: pnpm: not found\n"
        watch.add(Data((line + String(repeating: "x", count: 6000)).utf8))
        #expect(watch.found == "pnpm")
    }

    @Test func execWatchFindsMatchAfterLargeEarlierChunk() {
        let watch = ExecNotFoundWatch()
        watch.add(Data((String(repeating: "x", count: 6000) + "\n/work/.rmj/exec: 3: exec: pn").utf8))
        #expect(watch.found == nil)
        watch.add(Data("pm: not found\n".utf8))
        #expect(watch.found == "pnpm")
    }

    @Test func execWatchFindsMatchAcrossEveryTwoChunkSplit() {
        let bytes = Data("/work/.rmj/exec: 3: exec: pnpm: not found\n".utf8)
        for split in 1..<bytes.count {
            let watch = ExecNotFoundWatch()
            watch.add(Data(bytes.prefix(split)))
            watch.add(Data(bytes.dropFirst(split)))
            #expect(watch.found == "pnpm", "Split at byte \(split)")
        }
    }

    @Test func execWatchRequiresExecMarker() {
        let watch = ExecNotFoundWatch()
        watch.add(Data("foo: not found\n".utf8))
        #expect(watch.found == nil)
    }

    @Test(arguments: [false, true])
    func execWatchKeepsFirstMatch(oneChunk: Bool) {
        let watch = ExecNotFoundWatch()
        let first = "/work/.rmj/exec: 3: exec: pnpm: not found\n"
        let second = "/work/.rmj/exec: 3: exec: uv: not found\n"
        if oneChunk {
            watch.add(Data((first + second).utf8))
        } else {
            watch.add(Data(first.utf8))
            watch.add(Data(second.utf8))
        }
        #expect(watch.found == "pnpm")
    }

    @Test(arguments: ["pnpm;id", "pnpm|id", "$(id)", "pnpm&", "pnpm>file"])
    func execWatchRejectsShellMetacharacters(_ program: String) {
        let watch = ExecNotFoundWatch()
        watch.add(Data("/work/.rmj/exec: 3: exec: \(program): not found\n".utf8))
        #expect(watch.found == nil)
    }
}
