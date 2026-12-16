# RMJ architecture

## Targets

```
Package.swift            swift-tools-version 6.0, macOS 14 deployment target, no dependencies
Sources/RMJCore/         everything testable; imports Foundation, Darwin, Security (Keychain),
                         SQLite3; never SwiftUI or AppKit
  Net/                   TailnetState (tailscale status --json), DestinationProbe, BoxStream + BoxStreams (one ssh session per box), BoxSensors (the probe's
                         counters and SensorRates), SSH (argv builder, fixed options, address
                         verification), Rsync
  Routing/               RulesFile (Codable JSON, strict validation, atomic save), Router, Explain,
                         Tenants, RepoIdentity, Capacity
  Run/                   RunEngine (rmj run), Sync (locked), BoxRun (rx-run.sh contract: argv,
                         launch record, streaming), LocalRun, Cancel, Reconcile (.launch/.rc/.meta,
                         boot id), Warmth (cold marker)
  Registry/              the More apps list: decoder and rules (the registry's CONSUMER.md), store under ~/.rmj/registry, icon check
  GitHub/                GHClient (gh auth token, conditional requests), RunsPoller, RunnersPoller,
                         QueueReason, Rerun
  Ops/                   AddDestination, RunnerStack (deploy, start/stop, recreate when idle),
                         Registrations (list, prune), Images, Heartbeat
  Store/                 Database (SQLite actor), Schema + migrations, Retention, Queries, LogPull
  Hooks/                 Guard (the remote-build guard port), Installers (ClaudeCode, Codex, OpenCode,
                         Hermes), Shims
  Agent/                 MCPServer (JSON-RPC over stdio), MCPTools, AgentJob/AgentCLI/AgentAccess (agent runs,
                         U14), Redaction (escapes, invisible Unicode)
  Panel/                 what the app draws, as plain values the tests can read: PanelLoader and PanelSnapshot,
                         JobRowPresentation and filter, DestinationCardPresentation, SensorChips, RoutingPresentation,
                         RunReport and LogDocument, DemoShots (the fixtures behind --render-screenshots)
  Sinks/                 log streaming: config, spool, shipper, drainer, formats (see Log streaming)
  Notifications/         NotificationPlanner and settings (which events notify, once)
  Releases/              ReleaseFeed and UpdateChecker (standing, can update)
  Ops/BuildEnvironments  the shipped toolchain images (rx-rust, rx-node, rx-python, rx-go) and the programs each must hold
  Ops/ImageRecipes       how a required program gets into an image: a recipe or the destination's `install` line, appended to the shipped Dockerfile by Setup
  Ops/ImageDockerfiles   where an image's Dockerfile lives (`<home>/images/<dir>/Dockerfile`, which wins over the shipped one), its validation and the editor's save; Setup builds any routed image that has one, and the box card's "Edit Dockerfile" writes it
  Ops/MissingProgramRecorder  a box job that ends 127 with `exec: X: not found` adds `image:X` to the destination's `requires`
  GitHub/RepoStar        the footer's star offer: asks `gh` once, remembers a star in config.json
  Support/               ProcessRunner, Executables, RMJHome, Clock, SafeFile, Keychain
Sources/RMJ/             SwiftUI app: RMJApp, PanelModel (polls, holds the state the views read), PanelView,
                         JobsTab and JobExpansion, DestinationsTab and SensorViews, RoutingTab and RuleEditor,
                         ReportWindow, SettingsView + panes, Theme, Looks, Components, Collapsible (the one
                         open/close motion), UpdateInstaller (runs the bundled install.sh), StarOffer,
                         LoginItem, AlertCenter, ScreenshotRender
Sources/RMJCLI/          `rmj` (installed name): run, route, jobs, job, log, failures, destinations,
                         runners, rerun, hooks, guard, prune, mcp
Tests/RMJCoreTests/      <Topic>AcceptanceTests (Codex), <Topic>RegressionTests, Fixtures/
Support/                 Info.plist, toolchain, AppIcon.icns, MenuBarIcon.pdf
Support/box/             rx-run.sh, preludes/<repo>.sh, images/<name>/Dockerfile (shipped to boxes)
Support/runner-stack/    the vendored fleet-runners compose stack (docker-compose.yml, Dockerfiles,
                         entrypoint.sh, README.md); the source of truth once D1 is decided
Support/hooks/           the guard's shell cases (run against the installed binary)
Brand/                   SVG sources for the icons
scripts/                 check.sh, bundle.sh, install-from-source.sh, release.sh, render-icons.sh,
                         make-signing-identity.sh, perf.sh, acceptance.sh
install.sh               the one-line installer, also bundled in the app for Update
```

## What "rx" means here

`rx` was the predecessor script in `~/agent-os`; RMJ replaced it and nothing of it runs any more. `~/.local/bin/rx`
is only a forwarder to `rmj run` / `rmj jobs` / `rmj log` for stale callers (`rx facts` and `rx hosts` become
`rmj route -- true`, which reports where a command would run and runs nothing). The name survives inside RMJ as the
box-side convention, kept so boxes already set up keep working: `Support/box/rx-run.sh` (shipped to the box, starts the
container and holds the waiter), the images `rx-rust`, `rx-node`, `rx-claude`..., the `<home>/rx/` folder a run leaves
its files in, and the destination role `"rx"` (takes jobs). The Mac side is RMJ alone: RunEngine, BoxRun, Reconcile.
The contract is in docs/ROUTING.md, "The rx contract".

## Data flow

```
 agent shell ---(hook: rmj guard)---> blocked with the `rmj run` form, or passes
 rmj run -- cmd ---> Router (rules.json + cached tailnet/probe state) ---> destination | local
                       |                                   |
                       |                 Sync (rsync over ssh, tailnet address verified)
                       |                                   |
                       |                 BoxRun: rx-run.sh starts the container, streams, waiter
                       |                 writes .rc .meta .log on the box, removes the container
                       |                                   |
                       +----> Database actor (ledger: job, job_event) <---- Reconcile (.rc/.meta)
                                           ^
 GitHub pollers (runs, jobs, runners) -----+----> QueueReason, Rerun
 Box streams (ssh), Heartbeat ---------------+
                                           |
                     AppStore (@MainActor) ---> PanelView (Jobs, Destinations, Routing, History)
                                           |
 rmj CLI / rmj mcp ---(read-only SQLite)---+---> stdout JSON
```

Writers: every process (the app, each `rmj` invocation) opens the SQLite file through the same
`Database` code; the actor serialises writes within a process, SQLite (WAL, `busy_timeout` 5 s)
serialises them across processes. Every state change is one transaction with a precondition on
the previous state, so a late event never moves a settled row backwards; `job.id` is unique;
migrations take a lock row first. The app watches the file and re-queries, so the panel shows a
CLI's writes within a second. When the app is not running, `rmj run` still records everything.

## Pollers and budgets

| Poller | Active (panel open or a job running) | Idle |
|--------|--------------------------------------|------|
| TailnetState | 10 s | 60 s |
| Box stream (per destination; one ssh session, a light frame every 10 s, docker every 60 s, rare checks every 5 min; 30 s of silence marks the box unreachable) | 10 s | 10 s |
| GitHub runs and jobs | 15 s | 120 s (300 s for a repo with no run in a day) |
| GitHub runners | 60 s | 10 min |
| Local log tail (one running rx job) | streaming | none |

Box sensors ride on the same probe (U15): `virt`, `cpustat`, `swap`, `net`, `psi` and `hwmon` steps read
kernel files only (`systemd-detect-virt`, `/proc`, `/sys`; nothing installed, no sudo) into one
`SensorSnapshot`, with every number validated and a bad step never discarding another. Counters are raw
totals: the Mac keeps the last 60 probes per box and `SensorRates` turns two of them into CPU busy percent
and network rates (a counter that went backwards, a reboot, voids the interval). The system kind (bare
metal, VM, WSL, container) decides nothing by itself: a temperature or fan chip exists only when the box
produced a reading, which WSL and most VMs never do.

Idle CPU under 0.3 percent; every poller is an actor with a timeout; a slow box never blocks the
UI; a failing poller yields a `Reading.failed(reason)` that the panel shows as unknown, never
green.

## The run engine, step by step

1. Resolve the checkout: git root, canonical origin owner and name, worktree path, branch, commit,
   dirty. Allocate the ULID and record `queued`.
2. Router: tenant deny, rules in order, chain with capacity and reachability (probe at most 60 s
   old, else one probe first).
3. Remote: ship `rx-run.sh`, the exec stub and the profile's prelude if the copies on the box
   differ (checksum); take the worktree lock through `rx-run.sh`; sync (`syncing`, its own
   duration); write the argv file; launch and read the launch record (`running`, or local
   fallback on `start-failed`); stream to the terminal, the local log copy and the panel's tail;
   while it streams, `rx-run.sh stats` is read every 10 s (`BoxLoad` parses the `docker stats` line) and the
   average goes into the job row (`avg_cpu`, `avg_memory_bytes`) like a local run's; settle from `.rc` and `.meta`
   (`done` or `failed`).
4. Local: run the argv (or `bash -c` in `--shell` mode) with the Mac's environment, location
   `local` with the reason and `environment: mac`, same streaming, same ledger, log written to the
   archive directly.
5. Cancel: `docker rm -f` by label over ssh (or SIGTERM then SIGKILL locally); the waiter records
   `cancelled`.
6. Reconcile (every `rmj` invocation, app launch, wake, 60 s while a job is `running` or `lost`):
   per online destination, read `.launch`, `.rc`, `.meta`, container presence and `boot_id` for
   each open job; settle, or mark `lost: destination rebooted` with the partial log; retry
   pending log pulls.

## Agent runs (U14)

U19 adds `--model` and `--session-id`/`--resume` to `AgentTask`; with a session, `AgentSession.decorate` mounts
`<home>/rx/.sessions/<sha256(repo slug)[0..16]>` at `/tmp/.claude/projects`, and the box waiter creates that directory
(mode 700, only that path shape) and prunes it after 14 days.

U20 adds `systemPrompt` and `attachments` to `AgentTask`. `AgentSession.send` rsyncs each attachment to `<home>/rx/.attach/<ulid>/<index>` after the tree
sync and before `go`, `decorate` mounts the returned directories read-only at their Mac paths, and `RunResult` carries `final`, `branch` and `location` for
`--json` (`AgentStream.finalText` on a box, the local stdout otherwise; `FinalText` cleans and redacts it).

`rmj agent run -- "<prompt>"` is an ordinary `rmj run` of `claude -p` with an `AgentTask` attached. The router, the
tenant deny and the local fallback are the run engine's own; a rule `{match: {command: ["claude"]}, image: "rx-claude"}`
sends it to a box, and `--to` still finds the destination's claude rule for the image. What the engine adds around the
box run (`AgentSession`, `AgentCredentials`, `AgentBranch`):

1. Credentials: the access token is read from the Keychain item `Claude Code-credentials` and its refresh token is dropped,
   so a box can neither renew the login nor invalidate the Mac's copy. A token with under 10 minutes left falls back
   with the reason `claude login expires soon`. The JSON goes over ssh stdin to `rx-run.sh secret` into a fresh
   directory on tmpfs (`/dev/shm` or `$XDG_RUNTIME_DIR`, mode 0700, created by that call and never reused), is
   mounted at `/run/rmj`, and a prelude moves it into the container's `/tmp`, which is a `--tmpfs`. `unsecret` runs
   when the run ends, fails or is cancelled. The token is added to the output redaction list.
2. Snapshot: before the sync, `AgentBranch.snapshot` records the tree the sync sends (HEAD, uncommitted and untracked files,
   minus the sync's fixed excludes) in the object store.
3. Result: the box directory is pulled into a scratch directory (git's own ignore list, no deletes, symlinks that leave
   the tree and files over 25 MB skipped) and `AgentBranch.record` commits it to `rmj/agent/<job id>`, parented on the HEAD
   at the start. Trees are built in an empty scratch repository that borrows only the checkout's object store, so the
   checkout's config, filters, attributes and hooks never run on what the agent returned; the worktree, its index
   and HEAD are never written. A result that cannot be imported returns exit 4.
4. `--require-box` turns every fallback (no rule, tailnet down, image missing, login expiring, ledger unavailable)
   into a failed job with exit 3 and the reason.

5. Network: agent containers sit on the internal docker network `rmj-agents` (no route out) and reach the vendor only
   through `rmj-egress`, a CONNECT proxy that tunnels HTTPS to the harness's hosts and refuses everything else
   (`AgentHarness.egressHosts`; started by `rx-run.sh egress` before the login is staged).
6. Slots: a destination admits `agent_slots` agent runs at a time (default 2, 1...16), a lock `slots:N:<home>/rx/.agent-slot`
   taken before the checkout lock, so agents never use build slots.
7. Visibility: on the box Claude runs with `--output-format stream-json`; the Mac turns the events into readable lines
   (`AgentStream`) before the log archive and the panel see them. Codex prints its own progress.
8. Agent containers keep no docker log (`--log-driver none`, attached by the waiter); the box log passes through a redaction filter (login tokens become `[redacted]`), and the staged login destroys itself
   after 10 minutes if the run never starts. The waiter keeps the checkout locked after the container ends until the Mac
   has pulled the result (`unsecret` releases it, or 10 minutes pass), so a queued run cannot sync over the files first.

## The GitHub side

`gh auth token` is the credential (the owner's logged-in `gh`); RMJ stores none of its own. Runs
and jobs come from `GET /repos/{owner}/{repo}/actions/runs?per_page=50` and the run's jobs, with
ETags; runners from `/repos/{owner}/{repo}/actions/runners` and `/orgs/{org}/actions/runners`
(the org call needs the PAT with the org permission, taken from the Keychain, read-only use).
Queue reason: the registrations for the job's labels, classified as stale (offline, idle), all busy,
none online, or dispatch delay. Rerun: `gh run rerun <id> [--failed]`.

### Burst runners (autoscale)

The static runners of a target are the floor. While the app runs, `RunnerScalingLoop` (every 15 s, nothing contacted
when no GitHub job is queued and no burst runner exists) counts the queued jobs a target can serve against its idle
runners; a job that waited 20 s with no idle runner starts one burst runner on the serving destination with the lowest
measured `(load1 + planned * 4) / cpus` that has a free slot (cap 3 per box, 8 GiB of the memory budget each, load
ceiling 0.9). Only destinations that list the target in `runner_targets` qualify, so tenants never mix. A burst runner
is a one-shot `docker run -d --rm` container `burst-<slug>-<6hex>` labelled `rmj.burst=<target>` on the stack's
network, with the same labels as the static runner; the PAT reaches it only as ssh stdin. One that took no job within
180 s, or has been idle 60 s, is removed. Adding a box to a target adds capacity with no other change. Actions go to
`~/.rmj/logs/scaler.log`; the menu bar footer shows the last one.

### Runner extras (a destination's own additions)

`~/.rmj/runner-extras/<destination>/` holds files RMJ writes beside the runner stack on that box: a
`docker-compose.extra.yml` (merged last into `COMPOSE_FILE`) and what it builds from. They give runners what the bare
`gh-runner` image lacks (a toolchain image under its own tag, Postgres and Redis sidecars, cache volumes) without RMJ
knowing any repo. Their services start with the destination's runners and are not swept as orphans; the stack sync deletes
unknown files on the box, so every extras file is written back after it. Names are plain, at most 20 files of 1 MB, and
never replace a stack file. A container that is not one of the destination's runner targets is named `ci-*`, because RMJ
expects every `runner-*` container to be a target's.

### Repo renames

A repo renamed on GitHub keeps answering to its old name through a redirect, but a box runner's token request follows
none, so its runner never registers. `RepoRenameHealer` (GitHub/) asks `GET /repos/<name>` for every literal repo the rules
name (tenant repos, runner targets and labels, rule matches). The first check records GitHub's repo id per name in
`~/.rmj/repo_ids.json`; a later answer with another `full_name` is followed only when the owner is the same, the id equals
the recorded one, no other tenant holds the new name (by claim, pattern or owner) and the owning tenant set is unchanged.
A followed rename rewrites `rules.json` in all four places, copies the Keychain PAT to the new name, renames the box's
service in the destination's extras (only keys under `services:`; a clash or a `depends_on`, `links` or `volumes_from`
reference stops the heal) and records the destination in `~/.rmj/pending_repairs.json`. Any failed step restores the
extras, drops the pending entries it added and leaves the rules as they were. `RepoRenameWatch`, run every 10 minutes
by `AppBackground`, then sets each pending box up through `DestinationSetup.repair` (shared with the wizard and
`rmj destination setup`) and removes it from the pending file only when the box is ready and the rules did not change meanwhile.
Refusals are announced once; renames are logged to `~/.rmj/logs/renames.log`.

GitHub job ids are global, so the ledger rows of a renamed repo stay valid: `GitHubPoller.store` adopts a stored `gh-` job
that is not under the polled name (`Ledger.setRepo`) instead of inserting it again, which would fail on `job.id`.

The watched set starts from the destinations, not from the orgs: the tenants' explicit repos and globs, repo-scoped
`runner_targets`, repos with a self-hosted job in the ledger in the last 30 days, and repos the box streams saw a runner work
for. Each stream's heavy tier finds new `Runner.Worker` processes in `/proc` with shell builtins and reads the job's repo and
run id from that runner's `_diag/Worker_*.log` with one `docker exec` per job. A workflow step can write that log, so the
sighting is a claim: `GitHubPoller.noteBoxRepos` keeps a repo only when the destination's `runner_targets` name it or its
org, and only adds it to the poll list; the ledger rows still come from GitHub.

The same `docker exec` reads the runner's name (`agentName` in `.runner`, the name GitHub reports for the job). GitHub's org
runner list needs admin rights and RMJ did not register the fleet's runners, so this is how a job learns which box ran it:
`GitHubPoller.noteRunners` records the name in `runner_registration` under that destination (same `runner_targets` check) and
fills a stored job of that runner whose destination is empty; `store` finds it there for later polls. A name claimed by two
destinations stays unattributed, so a false claim can at worst mislabel a job of the claiming box's own tenant.

`GitHubPoller` keeps the last error of each failing repo (dropped when the repo polls cleanly or leaves the watched set).
`AppBackground.footerNote` carries the rate-limit pause or, failing that, `failureNote()`, through `PanelModel` and
`PanelSnapshot.githubProblem` to the panel footer; a failing poll is never silent.

### Box health sensors

The probe's `diskhealth` step reads what a plain user can: read-only mount, inode use, kernel I/O errors (only when the
log is readable) and SMART where `smartctl` runs without sudo. Fields it cannot read stay nil; the card's "Disk health" tile
says what was checked, so OK on a disk without SMART is never shown as a SMART pass. ssh to a box carries
`ForwardAgent=no`, `ForwardX11=no` and `ClearAllForwardings=yes` whatever `~/.ssh/config` says for the alias.

### Tenant style, order and tagging (U17)

`TenantConfig` (rules.json `tenants.<name>`) carries `style` (`TenantStyle`: colour `#RRGGBB`, pattern `none|stripes|dots`,
width, size, angle, scatter; each optional, `resolved(for:)` fills defaults, validated on load in `RulesValidation`) and `order`
(destination names of that tenant, each once). `Tenancy.ordered` applies a tenant's `order` to the whole written chain of the
matched rule before `local` cuts it: the tenant's boxes keep the slots they occupy and take the listed order, unlisted ones follow
in written order. `TenantOverview.summaries` is what Settings > Tenants reads (groups = two or more boxes, priority order).
`TenantEditing.apply` is the one writer for style, order and `assign(repo:tenant:)` (read, change, `RulesStore.save` with the
fingerprint, so a stale pane refuses). `JobRowPresentation.canTag` marks a local, non-GitHub job whose tenant is `unclassified`;
the Jobs row offers the tenants that have an enabled box (`TenantEditing.assignable`) and `assign` adds the repo to that tenant.
The app reads styles through `TenantPalette` (set from every loaded snapshot): `Color.wash(of:)`, `Theme.tenant` and `TenantPatternView`
(a Canvas, marks placed by a hash of their grid cell so scatter is stable between draws).

### Live pace (U18)

`BoxStream.setFrameInterval` re-derives the timing (`Timing.paced`: heavy stays 60 s, rare 300 s, silence three frames, 30 s at
least) and ends the running session through an `AsyncStream` signal; the supervisor reconnects at once, no backoff, over the same
ssh mux socket. `BoxStreams.onFrame` fires for every published result (no 60 s repeat suppression). In the app `LivePace` holds
the viewers (`panel`, `settings`): any on screen means 2 s, none for 5 s means 10 s; its `wait` replaces the loop's sleep and
returns early on a frame, never sooner than 1 s after it started.

### Box streams (U16)

The app keeps one long-lived ssh session per enabled destination (`BoxStream`, owned by `BoxStreams` in `PanelModel`)
instead of probing it. The session runs a read-only loop on the box (`DestinationProbe.streamScript`) that prints a frame
per turn: `@@name rc=N` sections closed by `@@end`. Tiers by cost: light every 10 s (kernel files read with shell
builtins; on bash 5 a light turn starts no process, because the box audit log records every one), heavy every 60 s (docker), rare every 5 min (images, disk health, tool checks). The first
turn runs all three. `FrameAssembler` cuts frames (256 KB limit, resynchronises at the next `@@clock `), `SectionCache`
merges them (a light frame needs every light section; heavy and rare sections stay for three periods and are then unknown,
never shown as current). A box that stops talking for 30 s, a tailnet that no longer shows it online (looked at once a
second) or an ssh that ends all publish `unreachable` with the last readings kept and dated. The address is resolved from
the tailnet before every connect; reconnects back off 2, 4, 8, 16, 32, 60 s with 20% jitter and reset after a frame. Equal
results are announced once a minute at most. Measured on ai-gamerina-eu: 0.5 s of box CPU over 29 light-tier frames at a
1 s interval, so about 0.2% of one core at the real 10 s rhythm. The panel adds a history sample every 30 s. Runner lists,
the scaler and the CLI still use one-shot probes.

## Log streaming

Optional (docs/LOG-STREAMING.md). `RunEngine` opens a `LogStream` per run when `LogStreamer.make` finds an
enabled sink that accepts the run's tenant (none: nothing is created). `OutputPump` feeds the displayed
bytes to the stream; `LogLineAssembler` cuts lines, strips escapes and `LogShipper` redacts and appends
batches to each accepted sink's `LogSpool` (`~/.rmj/spool/<id>/`, atomic `.batch` files). A
`LogSinkDrainer` per sink sends the oldest file through `LogSinkFormat` (Loki, Datadog, Elasticsearch
encoders) and deletes it after a 2xx; a flock on the spool makes one drainer at a time, whether in the
CLI (while the run lasts, plus 3 s) or in the app (`AppBackground`, every 5 s). Status goes to
`~/.rmj/log-sinks.json`, read by the panel glyph and by `rmj sinks`. Failed GitHub job logs are shipped
once archived (`LogStreamerArchive`). Secrets: Keychain `rmj.sink.<id>`.

## The guard's visibility

`rmj guard` returns 0 at once when `RMJ_GUARD` is exactly `off` or `guard_enabled` is `false` in `config.json` (an unreadable
file leaves it on). Every block and advice is appended to `~/.rmj/logs/guard.log` (`GuardLog`: one cleaned tab-separated line,
O_APPEND, regular files of this user only, flock against the trim, newest 1000 lines kept) before the verdict is returned; a
log that cannot be written never changes the verdict. Settings > Hooks (`GuardCards`) reads the newest ten and holds the switch.

## The cleaner

`rmj clean` (`Sources/RMJCore/Clean/`) removes build scratch and idle agent worktrees named in `~/.rmj/clean.json`
(absent: `~/.cache/rmj-*` after 72 h; one bad target rejects the file). `Cleaner.run(apply:)` walks each target:
a `scratch` glob match is removed when it is a real directory, no process holds it (one `lsof` per run) and nothing
in the tree changed within `after_hours`; a `worktrees` candidate under `<repo>/.worktrees` must be registered,
not the main worktree, idle, clean, and have every commit on a remote, then goes through `git worktree remove`
(never `--force`, branch kept). Links are never followed. Without `--apply` nothing is touched. The trail: a
`clean.pending` marker before each removal, one line per item in `~/.rmj/logs/clean.log` after it, and
`clean_run`/`clean_item` rows in the ledger (schema step 3), all pruned at 90 days by `Retention`. With `schedule` in `clean.json`, `AppBackground` asks `CleanScheduler.runIfDue()`
every 10 minutes off the poll loop; the due check (newest `clean_run` older than `every_hours`) runs under `clean.lock`, a
history that cannot be read is not due, and the `start` line of `clean.log` ends with `schedule` instead of `cli`.

Settings > Cleaner (`CleanerPane`, `CleanerModel`) is the primary control: `CleanConfigStore` validates (`CleanConfig.validate()`)
and atomically writes `clean.json` (mode 0600, rename over the file; every edit starts from the file on disk), and
`CleanSettingsService` runs the cleaner with `source` "ui" and reads the history. "Remove" first re-checks and removes
nothing when the fresh check lists a path the confirmed one did not. A rejected file shows a "Reset to defaults" button.

## Keychain

Items `rmj.pat.<target>` (one per runner target; the Tokens sheet copies a stored token to every other
target of the same GitHub owner, on any destination), created from Settings > Destinations with the
PAT pasted once, readable by the app and the CLI (same signing identity, access group), never
exported. No file on a box holds a PAT: a deploy sends the values on the stdin of the ssh command that runs
`docker compose build/up/rm`, whose first step reads and exports them for that process alone, so compose
interpolates them into the runner containers' environment (the generated file says `${GH_PAT_X:?run through rmj}`,
so a manual `up` on the box fails loudly). `entrypoint.sh` unsets the PAT before a job runs; Docker keeps it in the
container config, so restarts and reboots work with the Mac off. The box keeps `.rmj-credentials`, the sha256 of
the values last handed over, which is how a rotated PAT is seen; a deploy also removes a `.env` an older RMJ left.
The streamed output of the deploy is scanned for the PAT values and redacted before it reaches the panel, the log
or the ledger.

Since 2026-10-31 every Keychain call (app, CLI, hooks) runs `/usr/bin/security` (`add-generic-password -U ... -T
/usr/bin/security`, `find-generic-password -w`, `delete-generic-password`) instead of the Security framework. An item
created that way trusts `security`, an Apple binary whose signature never changes, so no RMJ build is ever prompted,
the same as any other `security` item. A secret is in the arguments of `security` only while a write runs. Without
prompts allowed a call is killed after 5 s and counts as `denied`; the app waits up to 60 s for the user.
`Keychain.swift` is the only place that talks to it. The measurement below describes the per-binary model this replaced
and is kept as the reason for the change.

Measured 2026-10-27 with `scripts/keychain-check.sh` (ad hoc signed bundle, an update simulated by
re-signing both binaries with an empty entitlements blob: a new cdhash, same identifier and certificate): before the update the CLI that wrote an item reads
it and the app binary it named as trusted does not; after the update neither reads it. macOS answers
"authorization failed" where it would show the allow/deny dialog, which no headless process may
show. D7 therefore holds: only the app, which can show the dialog, reads a PAT from the Keychain,
and the CLI gets the value through `PatHandoff` (a file in `~/.rmj/handoff`, mode 0600, valid 60
seconds, taken once). Reads never prompt: the process turns the keychain dialog off.
