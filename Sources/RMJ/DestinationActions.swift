import AppKit
import RMJCore

/// The buttons of a Destinations card. Each one says what it will do before it does it, and what it did after.
@MainActor
enum DestinationActions {
    static func perform(_ action: DestinationCardPresentation.Action, on card: DestinationCardPresentation, model: PanelModel) {
        switch action {
        case .logs:
            NSWorkspace.shared.open(RMJHome().url.appendingPathComponent("logs", isDirectory: true))
        case .prune:
            Task { await prune(card) }
        case .rebuild:
            Task { await rebuild(card, model: model) }
        }
    }

    private static func ops(_ card: DestinationCardPresentation) -> DestinationOps? {
        guard let config = (try? PanelLoader())?.rules()?.destinations[card.name] else { return nil }
        return DestinationOps(name: card.name, config: config, home: RMJHome())
    }

    private static func prune(_ card: DestinationCardPresentation) async {
        guard let ops = ops(card) else { return alert("Cannot prune", "The rules file has no destination named \(card.name).") }
        do {
            let found = try await ops.pruneCandidates()
            guard !found.isEmpty else { return alert("Nothing to prune", "No stale registration for \(card.name) is older than 10 minutes.") }
            let list = found.map { "\($0.target): \($0.runner)" }.joined(separator: "\n")
            guard confirm("Delete \(found.count) stale registration\(found.count == 1 ? "" : "s")?", "Offline, idle, labelled \(card.name), older than 10 minutes:\n\n\(list)", button: "Delete") else { return }
            let result = try await ops.prune()
            let skipped = result.skipped.map { "\($0.runner): \($0.reason)" }.joined(separator: "\n")
            alert("Pruned \(result.deleted.count)", skipped.isEmpty ? result.deleted.joined(separator: "\n") : "Skipped:\n\(skipped)")
        } catch {
            alert("Prune failed", "\(error)")
        }
    }

    private static func rebuild(_ card: DestinationCardPresentation, model: PanelModel) async {
        guard let ops = ops(card), let address = await availableAddress(ops) else { return alert("Cannot rebuild", "\(card.name) is not reachable on the tailnet.") }
        guard confirm("Rebuild the images on \(card.name)?", "Runs docker compose build in \(ops.config.home)/infra/gh-runners, then builds any toolchain image the box lacks or whose Dockerfile changed. Running runners keep their image until they are recreated.", button: "Rebuild") else { return }
        // A box with no runner stack (only toolchain images) still gets its images: the two steps do not depend on each other.
        do {
            try await ops.rebuildImages(shell: SSHOpsShell(address: address, alias: ops.config.sshAlias))
            alert("Runner images rebuilt", "The next recreate of a runner uses them. Now the toolchain images.")
        } catch {
            alert("Runner image rebuild failed", "\(error)\n\nThe toolchain images are rebuilt next.")
        }
        repairImages(card, model: model, confirmFirst: false, confirmed: ops.config)
    }

    /// The card's "Rebuild image": makes every program the box lacks part of its image, then runs the same Set up / repair as Settings.
    /// RMJ's own recipe installs a program it knows; for any other it asks once for the install line and keeps it in rules.json.
    static func repairImages(_ card: DestinationCardPresentation, model: PanelModel, confirmFirst: Bool = true, confirmed: DestinationConfig? = nil) {
        // Set before anything can suspend, so a second press while this one waits or builds does nothing.
        guard model.imageWork[card.name] == nil else { return }
        model.imageWork[card.name] = "Waiting for your answer..."
        let name = card.name
        Task {
            defer { model.imageWork[name] = nil }
            let store = RulesStore(home: RMJHome())
            guard let shown = confirmed ?? store.load().rules?.destinations[card.name] else { return alert("Cannot set up", "The rules file is not valid.") }
            guard !confirmFirst || confirm("Rebuild the toolchain images on \(card.name)?", "Runs Set up / repair from this Mac over the tailnet: images that lack a required program or whose Dockerfile changed are rebuilt on the box (a few minutes). Running jobs and runners are not touched.", button: "Rebuild") else { return }
            // The name may have been given to another box while the dialog was open: only the one the card showed is rebuilt.
            guard case .valid(var rules, fingerprint: let fingerprint) = store.load(), var config = rules.destinations[card.name],
                  config.peerID == shown.peerID, config.tenant == shown.tenant else { return alert("Cannot set up", "The rules changed while you decided. Open the card again.") }
            var changed = false
            for gap in card.missingTools {
                for program in gap.programs where !BuildEnvironments.tools(for: gap.image).contains(program) {
                    let entry = "\(gap.image):\(program)"
                    var requires = config.requires ?? []
                    if !requires.contains(entry), !requires.contains(program) { requires.append(entry); config.requires = requires; changed = true }
                    let key = requires.contains(entry) ? entry : program
                    guard config.install?[key] == nil, ImageRecipes.recipe(for: program, image: gap.image) == nil else { continue }
                    guard let line = installLine(for: program, image: gap.image) else { return }
                    config.install = (config.install ?? [:]).merging([key: line]) { $1 }
                    changed = true
                }
            }
            if changed {
                rules.destinations[card.name] = config
                do { try store.save(rules, expected: fingerprint) } catch { return alert("Cannot save the rules", "\(error)") }
            }
            guard let current = store.load().rules else { return alert("Cannot set up", "The rules file is not valid.") }
            model.imageWork[name] = "Rebuilding images on \(name)..."
            let report = await DestinationSetup.repair(name, rules: current, home: RMJHome(), tailnet: await TailnetState.read(), imagesOnly: true,
                                                       // A progress line that arrives after the repair ended must not bring the status back.
                                                       notice: { text in Task { @MainActor in if model.imageWork[name] != nil { model.imageWork[name] = text } } })
            model.imageWork[name] = nil
            model.reprobe(name)
            let lines = report.steps.filter { $0.outcome != .unchanged }.map { "\($0.name): \($0.detail)" + ($0.outcome == .failed ? ($0.hint.map { ". \($0)" } ?? "") : "") }.joined(separator: "\n")
            alert(report.isReady ? "\(card.name) is up to date" : "Not ready", lines.isEmpty ? "Nothing needed changing." : lines)
        }
    }

    /// One Dockerfile line, run as root, that installs `program`; nil when the user cancels or gives something unusable.
    private static func installLine(for program: String, image: String) -> String? {
        let prompt = NSAlert()
        prompt.messageText = "How is \(program) installed in \(image)?"
        prompt.informativeText = "RMJ has no recipe for it. Give one shell command that installs it, for example: apt-get update && apt-get install -y <package>. RMJ runs it as root when it rebuilds the image and keeps it in rules.json."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        prompt.accessoryView = field
        prompt.addButton(withTitle: "Rebuild")
        prompt.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard prompt.runModal() == .alertFirstButtonReturn else { return nil }
        let line = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard ImageRecipes.isInstallLine(line) else { alert("Not a usable line", "It must be one line of plain text, at most 500 characters."); return nil }
        return line
    }

    private static func availableAddress(_ ops: DestinationOps) async -> String? {
        let tailnet = await TailnetState.read()
        guard case .online(let address) = DestinationResolver.resolve(DestinationTarget(alias: ops.config.sshAlias, peerID: ops.config.peerID), in: tailnet) else { return nil }
        return address
    }

    private static func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func alert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
