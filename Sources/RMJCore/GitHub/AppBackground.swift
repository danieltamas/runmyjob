import Foundation

/// What the menu bar app does without the CLI: polls GitHub for the watched repos (15 s with queued or running jobs,
/// 120 s otherwise) and reconciles detached rx jobs with their boxes, writing to the same ledger the CLI uses.
public actor AppBackground {
    public private(set) var githubPolledAt: Date?
    public private(set) var boxesPolledAt: Date?
    public private(set) var footerNote: String?
    /// The autoscaler's last action, for the footer.
    public private(set) var scalingNote: String?
    private var scalingRunning = false
    private var cleaning = false
    private var renameChecking = false
    /// Where the app shows a heal or a refusal (a notification); nothing until it is set.
    private var announce: @Sendable (String, String) -> Void = { _, _ in }

    private let home: RMJHome
    private let environment: [String: String]
    /// The sinks' drainers, rebuilt when the sink list or a secret changes; nil with every sink off.
    private var streamer: LogStreamer?
    private var streamerSignature = ""

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
        home = RMJHome(environment: environment)
    }

    public func setAnnouncer(_ announce: @escaping @Sendable (String, String) -> Void) { self.announce = announce }

    /// Repos a box's runners were seen working for, per destination, waiting for the next round to hand them to the poller.
    private var boxReports = [String: [RunnerJobSighting]]()
    /// Sightings already reported: a stream replays its last heavy section until the next heavy turn, so one arrives many times.
    /// Keyed by box, repo, run and runner: the jobs of one run can land on several runners, and a second box claiming the same
    /// runner must reach the poller, which then trusts neither claim.
    private var reportedRuns = Set<String>()

    /// What the box streams saw the runners pick up (`DestinationProbeResult.runnerJobs`). Only a sighting not reported before counts.
    public func noteRunnerJobs(_ sightings: [RunnerJobSighting], destination: String) {
        if reportedRuns.count > 1000 { reportedRuns = [] }
        let fresh = sightings.filter { reportedRuns.insert("\(destination) \($0.repo.lowercased()) \($0.runID) \($0.runner ?? "")").inserted }
        guard !fresh.isEmpty else { return }
        boxReports[destination, default: []] += fresh
    }

    /// Runs until the task is cancelled. A failure in one round is skipped; the next round tries again.
    public func run() async {
        guard let context = try? await RunCommand.open(environment: environment) else { return }
        var poller: GitHubPoller?
        var due = [String: Date]()
        var period = [String: TimeInterval]()
        var repos: [String] = []
        var reposAt = Date.distantPast
        var reconciledAt = Date.distantPast
        var archivedAt = Date.distantPast
        var cleanCheckedAt = Date.distantPast
        var renamesCheckedAt = Date.distantPast
        var tokens: (@Sendable (String) -> String?)?
        let scaling = RunnerScalingLoop(home: home, environment: environment)
        while !Task.isCancelled {
            refreshStreamer()
            let store = RulesStore(home: home)
            if case .valid(let rules, _) = store.load() {
                if let existing = poller {
                    await existing.update(rules: rules)
                } else {
                    let read = GitHubCommand.orgTokens(rules: rules, home: home)
                    tokens = read
                    poller = GitHubPoller(api: GHCLI(), ledger: context.ledger, rules: rules, orgToken: read)
                }
                if let poller {
                    // A repo a runner just started a job for is polled now, not at the next minute's refresh.
                    let reports = boxReports
                    boxReports = [:]
                    var urgent = Set<String>()
                    for (destination, seen) in reports {
                        if await poller.noteBoxRepos(seen.map(\.repo), destination: destination) { reposAt = .distantPast }
                        await poller.noteRunners(seen, destination: destination)
                        urgent.formUnion(seen.map { $0.repo.lowercased() })
                    }
                    if Date().timeIntervalSince(reposAt) > 60 { repos = (try? await poller.watchedRepos()) ?? repos; reposAt = Date() }
                    // One poll takes about a second and hundreds of quiet repos are due, so a sweep in list order kept a repo with a
                    // running job waiting for minutes. Each step polls the most urgent due repo: the shortest interval first (queued or
                    // running, then a run in the last day, then quiet), the longest overdue among equals. A slice of 20 s at most, so
                    // the rest of the round (archiving, scaling, the footer) is not held up behind the sweep.
                    // A run a box just started is polled now, at the active interval, whatever the repo's last period was.
                    for name in repos where urgent.contains(name.lowercased()) {
                        due[name] = .distantPast
                        period[name] = GitHubPoller.activeInterval
                    }
                    for name in repos where period[name] == nil { period[name] = (try? await poller.interval(for: name)) ?? GitHubPoller.quietInterval }
                    let slice = Date()
                    while Date().timeIntervalSince(slice) < 20,
                          let name = repos.filter({ due[$0, default: .distantPast] <= Date() }).min(by: {
                              (period[$0] ?? GitHubPoller.quietInterval, due[$0, default: .distantPast]) < (period[$1] ?? GitHubPoller.quietInterval, due[$1, default: .distantPast])
                          }) {
                        // A failed poll is shown in the footer (failureNote) and retried at the idle interval.
                        guard let result = try? await poller.poll(repo: name) else { due[name] = Date().addingTimeInterval(GitHubPoller.idleInterval); continue }
                        githubPolledAt = Date()
                        let wait = result.rateLimited ? GitHubPoller.idleInterval : (try? await poller.interval(for: name)) ?? GitHubPoller.idleInterval
                        period[name] = wait
                        due[name] = Date().addingTimeInterval(wait)
                    }
                    if Date().timeIntervalSince(archivedAt) >= 60 {
                        archivedAt = Date()
                        await archiveFailedLogs(ledger: context.ledger, archive: context.archive, tokens: tokens ?? { _ in nil })
                    }
                    footerNote = await poller.rateLimitedUntil() != nil ? await poller.footer() : await poller.failureNote()
                }
                // Off the loop: a stalled ssh to a box must not hold up polling, reconciling or log draining.
                if !scalingRunning {
                    scalingRunning = true
                    let ledger = context.ledger
                    let environment = environment
                    Task {
                        await scaling.tick(rules: rules, ledger: ledger, tailnet: { await TailnetState.read(environment: environment) })
                        self.scalingNote = await scaling.note
                        self.scalingRunning = false
                    }
                }
                // Off the loop, every 10 minutes: one GitHub call per repo the rules name, and a box set up again when a rename was followed.
                if !renameChecking, Date().timeIntervalSince(renamesCheckedAt) >= 600 {
                    renamesCheckedAt = Date()
                    renameChecking = true
                    let watch = RepoRenameWatch(home: home, notice: announce)
                    let environment = environment
                    Task {
                        await watch.check(tailnet: { await TailnetState.read(environment: environment) })
                        self.renameChecking = false
                    }
                }
                let live = ((try? await context.ledger.jobs()) ?? []).contains { !$0.state.isSettled && $0.github == nil }
                if Date().timeIntervalSince(reconciledAt) >= (live ? 20 : 120) {
                    reconciledAt = Date()
                    let tailnet = await TailnetState.read(environment: environment)
                    let boxes = BoxDirectory(rules: store.load(), tailnet: tailnet, factory: SSHBoxFactory())
                    await Reconciler(ledger: context.ledger, archive: context.archive, boxes: boxes).reconcile()
                    boxesPolledAt = Date()
                }
            }
            // Off the loop, one at a time: a cleaner walking a big tree must not hold up polling.
            if !cleaning, Date().timeIntervalSince(cleanCheckedAt) >= 600 {
                cleanCheckedAt = Date()
                cleaning = true
                let scheduler = CleanScheduler(ledger: context.ledger, home: home)
                Task {
                    _ = await scheduler.runIfDue()
                    self.cleaning = false
                }
            }
            await streamer?.drainAll()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    /// The sinks' drainers follow the config: rebuilt when the list or a secret changed, gone when every sink is off.
    private func refreshStreamer() {
        let sinks = LogSinkStore.load(home: home).sinks
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let signature = "\(LogSinkStore.revision(home: home))|" + String(decoding: (try? encoder.encode(sinks)) ?? Data(), as: UTF8.self)
        guard signature != streamerSignature else { return }
        streamerSignature = signature
        streamer = LogStreamer(home: home, sinks: sinks)
    }

    /// A failed GitHub job's log is archived once, as soon as it is seen; a fetch that failed leaves a pending entry and is not retried here.
    private func archiveFailedLogs(ledger: Ledger, archive: LogArchive, tokens: @escaping @Sendable (String) -> String?) async {
        let failed = ((try? await ledger.jobs()) ?? []).filter { $0.github != nil && $0.state == .failed }.prefix(50)
        var fetched = 0
        for job in failed where fetched < 3 {
            if (try? await archive.entry(jobID: job.id, side: "local")) != nil { continue }
            fetched += 1
            let problem = await GitHubJobLog.archive(ledgerID: job.id, ledger: ledger, archive: archive, secrets: [], token: tokens)
            if problem == nil, let document = LogDocument.load(jobID: job.id, home: home) { streamer?.shipArchived(job, document: document) }
        }
    }
}
