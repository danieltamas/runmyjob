# LOG

## 0.19.1 (2026-12-24)

- Tests on your runners that read many rows from the box's Postgres or Redis no longer wait about 44 ms per answer. The relay between a job and those services held small packets back; it now sends them at once. On one repo a speed test went from 385 ms to under its 200 ms limit with no code change, and the whole test step from 852 to 755 seconds. Press **Set up / repair** on each box once to get it: the runner image is rebuilt and the runners restart.

## 0.19.0 (2026-12-16)

- A box now gets every image your rules send to it, with one click. Before, an image named by a profile (for example `rx-demoanaf`) failed Setup with "no Dockerfile ships with RMJ" and had to be built on the box by hand. Now Set up / repair and **Rebuild** build it from a Dockerfile you keep in `~/.rmj/images/<name>/Dockerfile`, and rebuild it when that file changes.
- The box card lists an image the rules send there but the box lacks, marked "not on this box", with a **Build missing images** button. Each image also has **Edit Dockerfile**: an editor that saves the file, and can build it at once. A new image starts from a Node, bun and pnpm template.
- Images that are not `rx-*` (a profile's own image) are built the same way when you save a Dockerfile for them. The runner stack's own images are left alone.
- The card's **Rebuild** button now also builds the toolchain images, and does so even when the runner-stack rebuild fails. A failed build now tells you where to fix it.

## 0.18.2 (2026-12-11)

- RMJ no longer burns 30 to 45% of a CPU core while it sits in the menu bar. The glow on the "Star on GitHub" button and the turning fan icon on a box card were SwiftUI loops that re-drew the whole panel on every screen frame, even with the panel closed. Both now run as Core Animation loops, and the glow stops while the panel is hidden or Reduce Motion is on. An idle RMJ now sits at 1 to 4%.

## 0.18.1 (2026-11-29)

- After **Rebuild image**, the card reads the box again at once. Before, a rebuilt box kept saying "missing pnpm" for up to five minutes, so the button looked as if it had done nothing.
- While an image rebuilds, the card says so in place of the button, and a second press does nothing. A rebuild can take many minutes on a box with a slow link to the registry (ai-gamerina-eu downloads at a few hundred KB/s).

## 0.18.0 (2026-11-29)

- A box that lacks a program a job needs can now be fixed from the Destinations card. When a job on a box ends with `exec: uv: not found`, RMJ notes it for that box and image, the card lists it as missing, and a new **Rebuild image** button rebuilds the image with the program added. RMJ knows how to install pnpm, yarn, bun, uv and the common apt tools; for anything else it asks once for the install line and keeps it in `rules.json` under `install`, so every later rebuild includes it.
- `requires` entries may name one image (`rx-node:uv`) instead of every image on the box, and `install` gives the line that installs an entry. Rebuild image touches only the toolchain images: running jobs and runners are left alone.
- The card no longer tells you to edit a Dockerfile by hand.
- `--to local` now simply runs the job on this Mac. Before, it logged `unknown destination local` as the reason.
- Saving `rules.json` is now serialized, so an edit in the app and a note written by a job cannot overwrite each other.

## 0.17.5 (2026-11-29)

- `pnpm` commands now run on a box. The Node image (`rx-node`) held only Node and bun, so `pnpm build` or `pnpm typecheck` in a repo routed to a box ended at once with `exec: pnpm: not found`, exit 127. The image now enables corepack, so each repo gets the pnpm version its `packageManager` field pins, and Setup checks that `pnpm` is present. A box with an older `rx-node` image rebuilds it the next time you run Setup.
- A repo that uses private GitHub Packages still needs its own profile with the token file mounted, as `rmb` has.
- The box script no longer prints `/proc/<pid>/cmdline: No such file or directory` at the top of a job log when a previous waiter has already exited.

## 0.17.4 (2026-11-28)

- A job on one of your own runners now says which box ran it. Until now every such job read `self-hosted`: GitHub only tells an org admin which box a runner lives on, and runners you set up yourself were in no RMJ record. When a runner starts a job, the box now reports the runner's name along with the job, so the panel and history show the box (for example `ai-gamerina-eu`) within about a minute of the job starting. Jobs from before the update keep saying `self-hosted`.
- A box can only name itself for repos its runners are set up for, and never for another tenant's repo. If two boxes claim the same runner, RMJ names neither.

## 0.17.3 (2026-11-27)

- RMJ no longer sits at the top of Activity Monitor's energy list. It polled every repo of every org named in a tenant's `owners` (894 repos here), one `gh` call each at least every 5 minutes: about 100 `gh` processes a minute. It now watches only repos that can run on your boxes: the repos and globs you list, the repos your runners are set up for, repos that ran self-hosted jobs in the last 30 days, and any repo a box's runner is seen working for. After the update: 2 `gh` processes in 2 minutes, RMJ about 3.5% CPU.
- Boxes report their own jobs. Once a minute the box stream looks for a new GitHub runner job and reads its repo and run id from the runner's log (one `docker exec` per new job), so a job in a repo RMJ did not know about shows up within a minute and is polled at once. A reported repo is kept only if that box's runners are set up for it or its org.
- Changed: `owners` only decides which tenant a repo belongs to. GitHub-hosted jobs in org repos that never used your runners no longer appear in the panel; list a repo in `repos` to keep watching it. A queued job in an org repo that has never used a runner stays unseen until a runner takes it.
- The box stream starts far fewer processes on the box, so a host that audits every command (auditd) logs about 40 records a minute instead of about 205 (measured on one box).
- The command guard no longer blocks `rmj run -- bash -c "..."`: a `-c` payload already under `rmj run`, `rx` or `RX_LOCAL=1` counts as routed.

## 0.17.2 (2026-11-08)

- Settings > About no longer says "built from source" for a release you installed. Every release carries its own tag in the app bundle, and About added "built from source" whenever any tag was there, so every install since 0.1.0 looked like a local build. It now shows just the version (`v0.17.2`); a build from a checkout still says `v0.17.2 + 2 commits (abc1234), built from source`, and one with uncommitted changes says so. Update checks were never affected.

## 0.17.1 (2026-11-07)

- RMJ no longer grows by about 3 GB a day. Every 16 KB of output RMJ read from a box stream (the live sensors and logs that stay open for days) was kept in memory until the stream ended, which a box stream never does: after three days the app held 9.4 GB, almost all of it pushed to swap. Each read is now released as soon as it is handled. Quitting and reopening an older version frees the memory, but it grows again until you update.
- A running GitHub job now settles within its poll interval. RMJ polled your repos in list order, about a second each, so with hundreds of quiet repos due at once a repo with a running job could wait minutes for its turn. Each step now polls the most urgent repo first (queued or running, then active in the last day, then quiet), and a sweep yields after 20 seconds so the rest of the panel keeps updating.
- Not verified: the memory staying flat over a day of streaming (the cause was confirmed in a heap dump of the running app: 580,153 retained 16 KB buffers) and a running job settling under load. No tests were added for either change.

## 0.17.0 (2026-11-04)

- GitHub jobs of a renamed repo no longer stay "running" forever. After `lexito.ro` became `kazu`, GitHub served the old runs under the new name while the ledger held them under the old one; every poll of the repo tried to store them again, failed on a duplicate job id, and stopped after the first job, so finished jobs kept showing as running (a 4-minute gate showed 21 minutes). The poller now moves such rows to the new name and carries on.
- A failing GitHub poll now shows in the panel footer ("GitHub polling failed for <repo>: <reason>", hover for the full text) instead of failing silently, and clears when the repo polls cleanly again. The GitHub rate-limit pause is shown there too; it was computed but never displayed.
- Database errors in the `rmj` command now print the real SQLite message instead of "error 1".
- Not verified: the footer message itself (no poll was failing to trigger it) and a rename of another repo end to end; the fix was confirmed by polling kazu by hand, which moved 587 rows and settled the stuck jobs. No tests were added for either change.
## 0.16.0 (2026-11-03)

- A full box no longer sends your job to the Mac. When every box a rule names was skipped only because it was full (at `max_jobs` or over its memory budget), `rmj run` now prints `rmj: waiting for room on the box: <reason>`, checks again every 10 seconds, and runs on the box as soon as there is room. If there is still no room after two hours the job is not run (exit 3, with the reason) rather than run on the Mac, and Ctrl-C while waiting stops it. Before this, a second demoanaf run started while the first used the box's memory ran on the Mac, where the real `gateway/.env` is and the test services are not. A box that is offline, a tenant deny, no matching rule and `RX_LOCAL=1` still fall back at once. Known gap: a waiting job has no row in the panel until it starts; only the terminal shows the wait.
- Env files never reach a box. The tree sync now leaves out `.env` and `.env.*` in every repo and every folder, whether or not the repo git-ignores them, except the usual non-secret templates (`.env.example`, `.env.sample`, `.env.template`, `.env.test`, `.env.defaults`; an ignored one stays out). A production `.env` on a box would be loaded by bun for anything run there. Files already on a box are removed by the next sync of that repo when Homebrew's rsync is installed; with macOS's built-in rsync (which cannot delete excluded files) a `.env` already on a box stays until you delete it. Behavior change: a repo that tracks an env file other than those templates no longer gets it on the box.
- Known gap: a job waiting for room has no row in the panel, so `rmj cancel` and the panel cannot see it; Ctrl-C in the terminal stops it.
- Not verified: a real job that waits for a full box and then runs, and a sync of a repo with a tracked `.env`; both are covered only by a temporary-directory rsync and the unit tests of the wait.
## 0.15.0 (2026-11-03)

- A rule that names a box but has no image or profile now says so. There is no default image: such a rule never runs in a container, and the job ran on the Mac with only "no container for this rule". Now `rmj route` prints `matched, but no image: will not run in a container`, `rmj run` records `rule "<name>" matched, but no image: will not run in a container` as the reason, a rule whose profile does not exist says that, the rule editor shows "none" in the Image field with a red note, and the routing list marks the rule "no image". The local fallback is unchanged; `--require-box` still makes a missing container a hard stop.
- A job kept on the Mac on purpose (`RX_LOCAL=1`) is no longer shown as an unclassified repo. It keeps its tenant, so the "Run remote" menu, which tried to add a repo to a tenant that already had it and did nothing, is gone for those rows. The row shows a "forced local" chip instead, so you can tell an agent's choice from a routing fallback.
- Builds on a box that you reach as root no longer fail with "permission denied" when installing dependencies. The tree sync copied the Mac's file owner (uid 501) onto the box, and RMJ's containers drop capabilities, so root could not write those files. The sync now leaves owner and group out, so files belong to the login user. Files already on a box keep their owner until you change it once (`chown -R` on that checkout's `rx` folder).
- Not verified live: a full test suite on a box through the new profile for demoanaf and easyapi, and the sync change on every box.
## 0.14.1 (2026-11-03)

- A box can now run CI for your own repos. Setting a runner target on a Gamerina box for a repo of your `personal` tenant (a shared tenant, one person's own repos) was refused with "which tenant does not own". A shared tenant is not a company, so any box may serve its repos; a repo of a company tenant is still refused on another company's box. Behavior change: runner targets owned by a shared tenant are accepted on every destination.
- One GitHub token per owner, on every box. Adding a second repo of the same owner showed the token as "missing" and asked for it again, because RMJ keeps one Keychain item per repo. The Tokens sheet now copies a token already stored for that owner, from this box or any other, to the new repo, so the same token covers all your repos. A token that cannot see a repo still fails at Set up / repair, which says so. Not verified live: registering a runner for a personal repo on a box.
- Behavior to know: the tenant pane's Add field still refuses patterns such as `owner/app*`; give it the exact `owner/name`.
## 0.14.0 (2026-11-02)

- A renamed GitHub repo no longer strands its runner. When `lexito.ro` became `kazu`, the box runner kept asking for the old name, GitHub answered with a redirect, no token was issued and the jobs queued with "0 online". RMJ now checks every repo your rules name every 10 minutes (the first check only records each repo's GitHub id). When a repo comes back under a new name with the same owner and the same id, RMJ updates the rules, copies the Keychain token to the new name, renames the box's service in its runner extras and sets the box up again, and tells you. A box that is off is set up when it returns.
- RMJ will not follow a rename it cannot trust: a move to another owner, a name that another repository or another tenant holds, a repo whose id was never recorded, or an extras file that already defines the new service or lists the old one under `depends_on`. It tells you once and leaves the rules alone. Renames are logged in `~/.rmj/logs/renames.log`.
- The box's runner no longer follows redirects on the token request and says what GitHub answered (renamed, moved, or a bad token) instead of a generic message.
- Verified: acceptance tests for the heal, the extras rename and the refusals. Not verified live: a real rename healed end to end, and the new entrypoint on a box.
## 0.13.0 (2026-11-02)

- Settings > Tenants: each tenant card now lists its repos, with a field to add `owner/repo` and a Remove button on each one. Before this, a repo could only be given to a tenant from the Jobs list or by editing `rules.json`, so a box could not be set to run CI for a repo no tenant owned (the Tokens sheet refused it with "which tenant does not own"). A repo belongs to one tenant: to move it, remove it from the old tenant, then add it to the new one. Removing is refused while a box still lists the repo as a runner target. Not verified: registering a runner for a newly assigned repo on a box.

## 0.12.0 (2026-11-01)

- A runner on a box no longer shows "version unknown": when a runner's image was rebuilt after it started, Docker reports an image id, so RMJ now reads the image the container was created from (`gh-runner:2.338.2`). Verified live against ai-gamerina-eu. Such a runner still runs the older build until it is restarted.

- The guard that sends an agent's tests and checks through RMJ is no longer silent. Settings > Hooks lists the last 10 times it blocked or advised an agent (command, repo, time; the full list is `~/.rmj/logs/guard.log`) and has a switch "Send tests and checks through RMJ": off means agents run their own tests and nothing is blocked. A headless job that must run its own tests (Bton's) can set `RMJ_GUARD=off` in its environment instead. Verified live: a `cargo test` in a Lexito checkout was blocked and logged, the same command with `RMJ_GUARD=off` ran. Not verified: Bton itself.
- Settings > Cleaner: turn automatic cleaning on and pick how often, choose what it removes (build-folder patterns and git repositories, each with its own idle time), look at what would go with "Check what would go", remove it after a confirmation, and read the history of runs. No file editing needed; a bad `clean.json` shows a "Reset to defaults" button instead of failing silently. A pattern made only of wildcards, or with `[ ]` classes, is refused because it could name every folder in its parent. Not verified live in the installed app yet.
- The app can run the cleaner on a timer (Settings > Cleaner, or `"schedule": {"every_hours": 24, "apply": false}` in `~/.rmj/clean.json`; 1 to 168 hours; `apply` false records a dry run in `rmj clean log`, true removes what a manual `rmj clean --apply` would). Off unless set. Not verified live yet: the app's timer (needs the app started with the schedule set).

- `rmj clean` removes stale build scratch and idle agent worktrees that pile up after builds (65 GB in three days was measured), and says what it did and why. It is a dry run unless you pass `--apply`. Targets are in `~/.rmj/clean.json` (default: `~/.cache/rmj-*` idle for 72 hours); a worktree goes only when it is clean, has every commit on a remote, was idle, and nothing runs in it. Every item is written to `~/.rmj/logs/clean.log` and to the history (`rmj clean log [--run <id>]`, kept 90 days).
- Verified live: dry run listed the leftovers, `--apply` removed two build directories (135 MB) and logged them. Not verified: removal of a real Lexito worktree (none qualified: all were dirty, unpushed, unregistered or recent).

## 0.11.0 (2026-11-01)

- `rmj agent run --attach <dir>` (up to four, 50 MiB in all) makes a directory of the Mac readable inside the agent's container, on a box or locally; `--append-system-prompt-file <path>` adds a system prompt from a file; `--json` prints one JSON object as the last line (`job`, `location`, `branch`, `exit`, `final`) so a caller reads the answer without parsing the log.
- `rmj --version` prints the app version instead of "nothing to run yet".
- An agent run reads the Claude login from the Keychain item of the user's account first; a stale item with another account name no longer wins and no longer makes runs refuse with "claude login expires soon".
- Verified live: an attached file read by Claude on a box, `--json` result, attachment removed afterwards. Not verified: a Codex run's `final` on a box (null).

## 0.10.0 (2026-11-01)

- Boxes stream instead of being polled: each keeps one ssh session that reports sensors, load, memory and disk every 10 s (every 2 s while the panel or Settings > Destinations is open), docker every 60 s and slow checks every 5 min. A box that goes quiet for 30 s turns grey with its last readings dated "as of HH:mm". Destination cards show a loading state while the first readings arrive.
- Settings > Tenants: every tenant is a collapsed card (colour mark, name, what it holds); one opens at a time to set its colour, pattern, width, size, angle and scatter, and the order in which a group's boxes are tried. "Remove tenant" asks twice and is refused while a box or rule still names the tenant.
- A job that ran on this Mac because no tenant claims its repo shows a "Run remote" chip that adds the repo to a tenant with boxes. It is not offered for jobs a box cannot run (Swift, Xcode, macOS-only scripts).
- `rmj agent run` takes `--model <name>`, and `--session-id <uuid>` / `--resume <uuid>` (Claude only) so a caller such as Bton can continue a conversation on a box. Transcripts stay in `~/rx/.sessions/<key>` on the box (mode 700, pruned after 14 days); the login never leaves the container's memory. Known risk: an agent that prints its own login file leaves it in that transcript.
- Faster: the app's redraw work is throttled while the panel is hidden, tab switches no longer lag, and Restart/Quit lose their hover background.
- Not verified: the live `--session-id` then `--resume` run on a box, the power-off scenario with the app open, and the app's CPU over ten minutes.

## 2026-10-27 - spec

- Name decided by the owner: RMJ, Run My Job; `rmj` is also the CLI for agents.
- Written: AGENTS.md, docs/PLAN.md (U0..U13, complete-when, measured-by, quality criteria, D1..D5),
  docs/ROUTING.md, docs/ARCHITECTURE.md, docs/DESIGN.md, docs/AGENT-API.md, SECURITY.md, README.
- Reference implementation that works today and that RMJ absorbs: `~/agent-os` commits 4e1fc7a
  (rx), 5dcba72 (guard), 07c813d (fleet-runners), all on main, not yet pushed.
- Facts that shaped the spec, all from 2026-10-27 on ai-eu-1: a atlas job queued 10 min
  behind a stale offline runner registration (U5 queue reason, U6 prune, the entrypoint sweep); the
  box froze 14:43-14:49 under a cold Rust build and the job showed failure with its step still
  running (U6 heartbeat, `lost` state); `cargo test -p <crate>` rebuilt bundled DuckDB for 18 min
  into a second build hash (warm/cold in History); an rx client killed at 600 s left a running
  container and no log until the box-side waiter existed (the rx contract's `.rc`/`.meta`/`.log`);
  twelve exited rx containers in Dozzle (containers never kept for visibility, logs instead).
- Codex review of the spec (docs/reviews/2026-10-27-codex-spec.md): 60 findings, 7 P0, 33 P1,
  20 P2. Folded in, same day:
  - P0: tenant classification (explicit repos table, `unclassified` routes local, never
    `personal` by default); ssh bound to the verified peer address with proxies and multiplexing
    disabled, rsync the same; argv preserved end to end with an explicit `--shell` mode; a launch
    record so exit 125 from a started command is never rerun locally; a per-worktree lock held by
    the box-side waiter from sync to container end (also fixes the ledger lock); the registration
    sweep restricted to this stack's own names, this box's label, older than 10 min (also shipped
    to the agent-os entrypoint, commit bfcdce8).
  - P1: location and fallback reason separate from lifecycle state; `environment: mac` for
    reduced verification; ULID before dispatch and in every remote name; memory budget per
    destination; streaming to the box log from the start plus boot-id based reboot reconcile;
    cancellation and detachment defined; timing provenance and monotonic elapsed; job-level
    GitHub timestamps, attempts and conclusions; every completed run's log archived on both
    sides with pending pulls and retries; retention from completion with active rows exempt;
    size caps; redaction before persistence; cross-process SQLite contract; the guard rewrites
    local-routed commands too so fallbacks are recorded; GitHub routing shown as label mapping,
    not app-controlled; pagination and backfill; rerun bound to repo and run; peer by node ID;
    wake handling; probe freshness before dispatch; disruptive runner operations gated with
    Drain; `cargo build` rule first; the ledger profile transcribed and tested; rows with branch,
    worktree, current step, last-output age, visible Log and Rerun on failures; queued
    observations; destination capacity and readiness.
  - P2: queue causes as observations; separate idle and active poll bounds; remote `.env`
    lifecycle; Keychain sharing proven in U0 (D7); MCP switch scope stated; MCP schemas,
    pagination, caps and pinned versions; shims limited to `cargo` and `just`; contextual guard
    cases; rules validation and atomic save; runner version and readiness; wrapping rules;
    per-action availability and stale markers; explain inputs; Restart and Quit; acceptance and
    `/goal` for U11-U13; the live test uses `--to`; fault suite listed; JSON instead of TOML (D8);
    warmth only from an explicit cold marker.
  - Declined, with reasons: transactional capacity reservation (one owner, two boxes; a
    best-effort count plus a memory budget is enough, and a wrong guess only means a slower
    build); a box-side timer for pruning (no agent or timer on boxes is a principle; an idle box
    keeps 30 days until the Mac touches it, documented); attempt history beyond a parent link
    (not needed to see what ran and reruns are rare); timeline charts in History beyond the day
    strip (sortable rows first; charts when the data exists).
  - P3 (13 findings) left for the units they belong to.

## 2026-10-27 - U0 skeleton (branch u0-skeleton)

- Built: Package (3 products, macOS 14), RMJCore Support (ProcessRunner, Executables, RMJHome,
  Keychain, KeychainProbe, PatHandoff), minimal app and CLI, theme/components/settings parts from
  MacMax, scripts (bundle, check, install-from-source, make-signing-identity, render-icons,
  keychain-check), install.sh, CI. UpdateController is not ported (U11, it needs the panel model).
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` exit 0 (30 tests: 21 U0 plus 9
  PatHandoff, Codex-authored, hashes unchanged); `scripts/keychain-check.sh` on build/RMJ.app, ad hoc:
  before an update the CLI reads what it wrote and the app does not; after, neither does. Verdict
  "not shared": D7 fallback (PatHandoff), see docs/ARCHITECTURE.md, Keychain. The script exits 0 on a
  conclusive verdict. Not run against /Applications (install-from-source not run) or with an "RMJ Local"
  identity (make-signing-identity.sh not run; it imports into the login keychain).
- Codex review: docs/reviews/u0-2026-10-27.md. The last round still lists 3 P2 items, declined with
  reasons there (ProcessRunner limits go to U4; same-user races).
- Test files: PatHandoffAcceptanceTests needed two inner `try` (Codex fixed after the owner released a
  stale axon claim).
- Owner accepted U0 as is on 2026-10-27: D7 fallback stands (keychain-check verdict "not shared"), the three declined P2s stand. Carry to U4: ProcessRunner session escape and an output cap.

## 2026-10-27 - U1 tailnet state and destination probe (branch u1-tailnet)

- Built: Core Net - TailnetState (parse + read, RMJ_TAILSCALE_FIXTURE), TailnetMonitor (10 s active / 60 s idle, wake,
  maxAge), DestinationResolver (peer by ID, tailnet address ranges, literal IP rules), SSH argv and rsync -e, DestinationProbe
  (one ssh call: docker, rsync, images, labelled containers with stats, cores, memory, load, boot id, clock offset).
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` exit 0 (61 tests); `RMJ_LIVE=1 swift test --filter Live`
  probes ai-eu-1 online at 100.79.69.60 with docker 29.9.0, rsync 3.4.1, images, runner containers; Codex final review
  NO FINDINGS (docs/reviews/u1-2026-10-27.md).
- Open: ProcessRunner output cap (U4). Acceptance tests: 14 original + 16 added by Codex after the wire-format change.

## 2026-10-27 - U2 ledger store, retention, log archive (branch u2-ledger)

- Built: Core Store - Database (SQLite actor, WAL, busy_timeout 5 s, BEGIN IMMEDIATE), Schema v1 (job, job_event,
  destination_sample, runner_registration, log_archive, schema_version), Ledger (forward-only advance with the precondition
  in the UPDATE, events by own time, fill for reconcile), LogArchive/LogWriter (redaction across chunks, 50 MB cap with
  marker, 2 GB quota, .part then atomic rename), LogPull (pending until a pull succeeds), Retention (30 days, 7 days for samples).
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` exit 0; 13 U2 acceptance tests (Codex-authored,
  hashes unchanged); Codex review NO FINDINGS (docs/reviews/u2-2026-10-27.md).
- Open: the app's DispatchSource watcher of the ledger file (U7); the destination_sample and runner_registration write APIs
  arrive with the units that fill them (U4, U6).

## 2026-10-27 - U3 rules file, router, explain, capacity (branch u3-router)

- Built: Core Routing - Rules (Codable, strict keys, duplicate-key and semantic validation), RulesStore (load fails closed,
  atomic save with fingerprint check), RepoIdentity/Tenancy/CommandWords, Router with explain, `rmj route` in the CLI.
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` exit 0; 28 U3 acceptance tests (Codex-authored,
  hashes unchanged); `rmj route -- cargo test` in ~/Sites/axon prints ai-eu-1 (live probe, twice); `cargo build` routes
  local by rule; Codex review NO FINDINGS (docs/reviews/u3-2026-10-27.md).
- Open: profiles and the ledger probe cache (U4); the app's rules editor (U7/U8).

## 2026-10-27 - U4 `rmj run`, box script, sync, reconcile, cancel (branch u4-run)

- Built: Core Run - RunEngine (ULID row first, route, lock, sync, launch record, streaming, local fallback, settle), BoxClient/SSHBoxClient
  talking to Support/box/rx-run.sh (embedded as BoxAssets.swift by scripts/gen-box-assets.sh; check.sh fails when stale), DockerPlan with
  profiles (ledger), TreeSync, Reconciler (reboot, unreachable x3, vanished, abandoned), cancel, LogSanitizer, AgentContext;
  `rmj run|jobs|cancel`. Ledger gained tenant/worktree/branch/commit/dirty/agent/session and `relocate`. ProcessRunner: output cap, stdin.
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` exit 0 (128 tests; 26 U4 acceptance tests Codex-authored, hashes unchanged);
  `RMJ_LIVE=1 swift test --filter Live` green against ai-eu-1 (cargo check, client task death + reconcile, cancel < 10 s, lock wait);
  `rmj run -- cargo check` in ~/Sites/axon: done, exit 0, location ai-eu-1, complete row (sync, box and Mac times, clock offset, log available,
  agent claude-code); same from crates/axon-core with `-p`.
- Spec changes: ssh multiplexing over RMJ's own sockets (was ControlMaster=no); U0 keychain tests opt-in (RMJ_KEYCHAIN=1); check.sh allows the macmax repo slug.
- Open: the last review finding (no-ledger fallback output) fixed but not re-reviewed; deferred items in docs/reviews/u4-2026-10-27.md; the ledger profile is untested against the dev pair; ledger probe cache
  (destination_sample) still unwritten (clock offset comes from the box's own clock instead); live concurrent-lock acceptance via the shipped rules (no rule has a lock besides ledger).

## 2026-10-27 - U5 GitHub runs, jobs, queue observation, rerun (branch u5-github)

- Built: Core GitHub - GHCLI (`gh api -i`, token per call, org PAT via GH_TOKEN), GitHubPoller (watched set, 30-day backfill, gap, ETag, pagination, 403 pause until reset
  persisted, per-attempt rows with markers, 15 s / 120 s intervals), GitHubMapping (skipped is not failed, timed_out is failed), QueueAnalysis (observation, cause only when
  exactly one fits), GitHubRerun (`gh run rerun <id> -R repo [--failed]` as argv, superseded attempts refused), GitHubRouting (label mapping, mismatch); `rmj github poll [--repo] [--watch]`,
  `rmj rerun <id>`, GitHub step and observation in `rmj jobs`. GitHub rows are excluded from rx reconciliation.
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` exit 0 (143 tests; 15 U5 acceptance tests Codex-authored, hashes unchanged; two expectations rewritten by Codex after a
  macro mis-expansion); read-only live poll of danieltamas/axon with a throwaway RMJ_HOME: first poll 64 runs / 508 jobs (2 min, sequential `gh` calls), second poll 2 s with no new runs, no new events.
  No rerun and no call to any atlas or ledger repo was made: the "atlas rerun" part of the /goal was replaced by this read-only check on the owner's instruction.
- Open: the live queued-job path (current step, observation) is covered by the fake-API tests only; Settings UI for the PATs (U8); GitHub log fetching; review declines in docs/reviews/u5-2026-10-27.md.

## 2026-10-27 - U6 destination operations (branch u6-ops)

- Built: Core Ops - OpsShell (ssh + rsync, secrets on stdin), RunnerStackDeployer (dry report, atomic .env mode 600, compose build/up, redaction, busy and PAT checks), RunnerOperations
  (start/stop/restart/recreate refused while busy naming the job; drain; cancel), RegistrationPruner (shape, label, offline, idle, >10 min, revalidated before each delete), Heartbeat (3 failures, wake reset, once),
  DestinationOnboarding (checks with hints, writes only when all pass), RunnerImages; GitHubRunners/GitHubWriteAPI; vendored Support/runner-stack; `rmj destination report|prune [--preview]`.
- Verified 2026-10-27: `scripts/check.sh --scratch ~/.cache/rmj-build` (161 tests; 18 U6 acceptance tests Codex-authored, hashes recorded; one compile fix applied as a Codex patch);
  live read-only on ai-eu-1: `rmj destination report` -> "deploy: no-op", runner-acme/ledger/atlas running version 2.338.2, images gh-runner:2.338.2 and rx-rust:latest;
  `prune --preview` listed one stale candidate (acme/atlas bf459794a71f-1793112347) and deleted nothing. org:Acme preview needs the Keychain PAT (403 without it). Nothing was deployed, restarted or deleted.
- Open: second review round fixes not re-reviewed; deploy CLI, PAT rotation, Settings UI, stack embedding in the bundle.

## 2026-10-28 - U7 panel, Settings, Destinations setup (branch u6-ops, uncommitted)

- Built: Core Panel (presentation, DemoShots, BoxInventory, LogTail, PanelLoader); app panel (Jobs, Destinations, Routing tabs in the Bton-style tab island, menu bar icon states, footer),
  Settings window (General, Tailscale, Destinations, Hooks/Notifications/Agent placeholders, Retention, About); Tailscale box inventory (OS from `tailscale status`, RAM/disk/OS release from the
  5-minute probe over the tailnet); `DestinationSetup` (prerequisites, rx images, runner stack with Keychain PATs, registration check; idempotent) behind the Add wizard, "Set up / repair" and
  `rmj destination setup <name>`; bundle.sh ships runner-stack and box images; tenant check of runner targets in rules validation.
- Verified 2026-10-28: `scripts/check.sh` green, 188 tests (U7 acceptance by Codex: 15 panel/layout, 12 setup; hashes unchanged; two Codex tests corrected by Codex after evidence: 71-char string, AX tree).
  Security + QA subagent reviews and a Codex read-only review (docs/reviews/u7-2026-10-28.md); fixed: failure badge marked seen while panel closed, multi-target registration check, PAT stored only after checks pass,
  single-save onboarding with targets, tenant check of runner targets, CWD never searched for support files, silent `docker compose build` failure, log tail refresh at settle, panel probes off the poll loop.
- Not exercised: no real setup, deploy or probe-with-new-fields against any box (live tests skipped); UI not exercised live by the owner.
- Open (from reviews, not fixed): runner readiness on cards is container presence, not GitHub registration; GitHub label mapping
  by repo target not by label; setup Close/cancel is held while running; PAT add/rotate UI after the wizard;
  no tenant-check acceptance test yet (Codex to author); owner approval of renders pending.

## 2026-10-28 (later) - U7 UI feedback round
- Buttons: one ActionButton (28 pt capsule; filled only for the single primary) behind PillButton, ChipButton and ModalFooter.
- Routing tab: rule cards are two lines (name + chain, match); opening a rule edits it in place (RuleEditorCard: save, delete, move, add rule) through RuleEditing; the explain card is "Where would it run?" with a description.
- Jobs: GitHub rows no longer show the cat glyph.
- Verified: swift test 188 passed, scripts/check.sh ok, renders inspected, installed.
- Done afterwards: durations now `2m 46s` (PanelFormat, DESIGN.md); Codex updated PanelAcceptanceTests after the stale Axon claim of its earlier session was released (axon bus release); 188 tests, check ok. (Superseded: durations as "2m 46s" (owner request) NOT applied: the Codex-authored tests hardcode "6 m 15 s" etc. and Codex was blocked by an Axon claim held by its earlier sessions. Needs the owner to release the claim or approve a test edit; PanelFormat change is 3 string literals.)
- Runner list is dynamic (owner feedback): runner services come from the destination's runner_targets. The bundled compose keeps its tuned services (ledger, atlas, acme); any other target gets a generated service in docker-compose.rmj.yml (RunnerCompose), written with .env, and `up -d` names only the configured services. The compose guard that rejected unknown targets is removed. The PAT prompt asks once per GitHub owner. Tests: RunnerComposeAcceptanceTests, RuleEditingAcceptanceTests (Codex); 202 pass.
- 2026-10-28 (round 3): History tab (settled jobs 2-30 days, 200 max), preset-based rule editor (What / Where / repos, More for the rest), New rule as the floating pill, "Test your rules" folded under the rules, runner readiness from GitHub registrations (name `<id>-<digits>`), GitHubRouting enforces the tenant boundary on its own, PAT rotation sheet (Tokens), More apps pane (Bton, MacMax, Axon, Cloak, run.dev), real RMJ logo in the panel header, README rewritten with Tailscale setup and the tailnet-only rationale. 219 tests, check ok.
- Open: agent hooks (U9) are not built: nothing yet redirects an agent's cargo/just to RMJ except explicit `rmj run`; Bton detection belongs there.


## 2026-10-28 (U9) - hooks for every harness
- Built: `rmj hooks install|status|remove [harness]`, `rmj guard` (Claude Code PreToolUse hook mode with `--hook`, plus `--command/--cwd`), `cargo`/`just` shims for Codex, OpenCode and Hermes (those harnesses' own hooks need user trust, so RMJ only ships shims), Settings > Hooks status. Bton and the old agent-os guard are detected, not required. Also live release checks on More apps, repo picker in the rule editor, History pagination, demo names in renders.
- Review: Codex read-only, 9 findings (2 P1, 7 P2), all fixed; docs/reviews/u9-2026-10-28.md. Re-probed by CLI: leading space, env prefix, `rmj run ...; cargo test`, `<<-` heredoc, RX_LOCAL, commit message mentioning cargo test, non-object hooks value left untouched.
- Verified: swift test 241 passed, scripts/check.sh ok, app reinstalled. Temp-HOME smoke test: install/remove idempotent, other hooks preserved.
- Open: the real ~/.claude/settings.json was not touched (owner runs `rmj hooks install`); agent-os link.sh still installs the old guard (disable it to avoid double guarding); guard routes by tenant ownership, not per-rule repo lists; shipped default rules still carry the owner's real names; no second Codex pass on the fixes (only re-probed).

## 2026-10-28 - no owner config in the source
- A fresh install now starts from an empty starter (Rules.starterJSON); the former default fleet rules live in the test fixture and in the owner's ~/.rmj/rules.json. Built-in tenant names and tenant colours by name are gone (colour is derived from the name). The guard allows a classified repo that no rule names. Tab switches no longer animate the whole tab content. 245 tests, check ok.
- Open: the bundled `ledger` profile (BoxAssets, Support/box/profiles) and the runner-stack compose services for ledger/atlas are still the owner's; they need a user profile directory (~/.rmj/profiles) and a generated compose.
- 2026-10-28 (no owner config in the repo): profiles are user files in ~/.rmj/profiles (ProfileStore), the bundled runner compose holds no services (all generated from runner_targets), Dockerfile.rust and the ledger profile are gone, the tenant deny is configured (`shared: true` marks a non-company tenant) instead of hardcoded names, docs/tests/fixtures use acme/globex/ledger/atlas. The owner's real rules.json and profiles live in ~/.rmj. 250 tests, check ok.

## 2026-10-28 (U10) - agent API
- Built: Sources/RMJCore/Agent (AgentAccess, MCPServer, tools, schemas, AgentCLI), `rmj mcp` (stdio), `rmj job|log|failures|destinations|runners` and `rmj jobs` with filters and `--json`, Settings > Agent access (switch plus the `claude mcp add` line). Acceptance tests by Codex: AgentAPIAcceptanceTests, AgentAPILogTests (hashes unchanged).
- Review: Codex read-only, 2 P0 and 7 P1/P2; fixed or answered in docs/reviews/u10-2026-10-28.md.
- Verified: swift test 265 passed, scripts/check.sh ok; stdio smoke test with a temp RMJ_HOME: initialize, access off -> isError, access on -> data, `rmj jobs --json`.
- Open: `rmj log --pull`, `destinations --probe`, `runners --prune` are not built (the doc no longer lists them); capacity and runner figures in `destinations` stay null until a probe cache exists; route over MCP takes no live probe.

## 2026-10-28 (U11) - notifications and release check
- Built: Sources/RMJCore/Notifications (JobNotice, NotificationSettings, NotificationPlanner), Releases/UpdateChecker, Support/ConfigFile (locked read-merge-write, shared with AgentAccess); app side AlertCenter (UNUserNotificationCenter, "Open log" action), Notifications pane switches, header update arrow, About status and Update button (opens the release page).
- Review: Codex read-only, 2 P0, 6 P1, 1 P2; fixed or answered in docs/reviews/u11-2026-10-28.md.
- Verified: swift test 279 passed, scripts/check.sh ok, jobs-update render shows the arrow, app reinstalled. One Codex test line (an unsatisfiable `#expect(!(a ?? "").contains(b))`) was fixed by Codex, hashes re-recorded.
- Open: an ssh-only failure on an online peer does not raise the unreachable notice; the in-place updater waits for U12; the arrow against a live GitHub feed needs the public repo.

## 2026-10-28 (U12 prep) - release scripts
- Built: scripts/release.sh (ad hoc, reproducible, --verify), acceptance.sh (steps 1-6), mcp-smoke.py, perf.sh, tap.sh, release-verify workflow, docs/RELEASE.md. Idle polling: one ledger read per snapshot, `tailscale status` every 30 s while nothing runs.
- Verified: `release.sh 0.1.0 --verify --ref HEAD` two builds identical; `acceptance.sh mcp` ok (8 tools, slowest 43 ms).
- Open: idle CPU measures 0.43% over 120 s against the 0.3% budget (streaming 0.33% against 2%); live, the 10-minute perf run, the public repo, tag, cask and release are not done. No Developer ID: ad hoc signing only.

## 2026-10-28 (registry) - More apps from the registry
- Built: Sources/RMJCore/Registry (decoder and rules, store, icon check, refresh rule, download; ported from MacMax), Sources/RMJ/MoreAppsModel.swift, MoreAppsPane on the registry (RMJ's own id "rmj" dropped), Support/Registry snapshot (scripts/registry-snapshot.sh, registry commit in Support/Registry/COMMIT) shipped by bundle.sh; the hard-coded list, its ReleaseFeed calls and Support/MoreApps are gone.
- Tests: Codex ported MacMax's two registry suites and added the CONSUMER.md acceptance lines; 304 tests pass unchanged.
- Release ping and confirmation added as the last step of docs/RELEASE.md (repository name runmyjob). Never run: there is no release to check it against.
- Docs: README, SECURITY (network), PLAN non-goals, ARCHITECTURE.

## 2026-10-28 - fixes after use

- Local runs whose `rmj run` client died stayed `running`: a client pid file plus a 30 s reconcile now settles them as `lost` after a 60 s grace.
- The rule editor widened the panel: Up/Down are icon-only; `RuleEditorLayoutTests` pins the width at 404 pt.
- GitHub rows had a Log button but nothing ever archived a GitHub job log: the button now runs `gh run view --job <id> --log` into `~/.rmj/logs/<id>.log` (redacted, capped). Archiving on completion for failed jobs (PLAN.md) is still open.
- Evidence: 317 tests pass, `scripts/check.sh` ok.
- Failed GitHub jobs are now archived automatically by the app's background loop (3 per round, once per job; a failed fetch stays pending). 317 tests, check ok.
- Machine cleanup (agent-os, uncommitted there): `rx` is a forwarder to `rmj run`; the old build guard and its tests are gone; CANON and rules/remote-build.md point at RMJ. Open: `rmj hooks install claude-code` (owner), then debug.
- Idle CPU: the panel loop now beats every 15 s when the panel is closed and nothing runs (5 s open, 1 s running); the failed-log archive runs once a minute. perf.sh 240 s: idle 0.29% (budget 0.3%), streaming 0.40%. The full 600 s run is still to do. `brag-output/` and `runmyjob.mp4` are git-ignored.

## 2026-10-29

- Job card redesign (context line, command well, local CPU/memory gauges), detail with phase bar and property rows, no inline log; one hover tooltip with the run's moments in its own window; even tab island; rows open on their own state; destination and job cards slide open (no fade).
- Local runs record average CPU and memory (`LoadRecorder`, schema v2: `avg_cpu`, `avg_memory_bytes`); shown on finished rows. Box runs are not measured.
- Settings > Destinations > Tokens now edits a destination's repo and org targets as well as its PATs.
- Routing tab: Test your rules first, workflows seen collapsed, tenant deny as a footer.
- Idle CPU budget relaxed from 0.3% to 0.4% (owner's call); perf.sh 300 s on this build: see the line below.
- perf.sh 300: perf: idle 0.24% over 300s (budget 0.4%)

## 2026-10-29 - release 0.1.0

- First public release: the menu bar app and `rmj` CLI. Routing of builds and tests to your Tailscale boxes with a local fallback, one Jobs list over 30 days with search and filters, Destinations with runners and capacity, Routing rules with a "Test your rules" dry run, GitHub job logs archived on demand and after failures, notifications, updater.
- Local runs record their average CPU and memory. Box runs are not measured yet.
- Ad hoc signed, reproducible build; no Developer ID, so a browser download is blocked on first open (install.sh and the cask fetch it without the quarantine flag).
- Pending: the second company (s1) scenario; `live` against a real box was not run for this release; the manual check of a failed job's log opened from its notification is not recorded.

## 2026-10-29 - required programs per box

- Why: remote `scripts/review-pr.test.sh` and part of `wt.test.sh` failed on `ai-gamerina-eu` with exit 127: the box has no zsh (`command -v zsh` empty), the tests call it. RMJ routed correctly; the box lacked a program nothing checked.
- New destination key `requires` (rules.json, `docs/ROUTING.md`): the programs and shells a box must provide. Validated as plain names, no duplicates. Setup checks each with `command -v` in the same ssh call as docker and rsync and fails with `missing on the box: zsh` plus an install hint.
- Acceptance tests (Codex): `RequiresManifestAcceptanceTests`.
- Open: install zsh on `ai-gamerina-eu` (`vboxuser` has no passwordless sudo; the owner runs it). The probe and the destination card do not show missing programs yet; only setup checks them.

## 2026-10-29 - release 0.1.1

- Destinations take a `requires` list of programs and shells the box must provide; Setup checks each and fails with `missing on the box: zsh` and an install hint (docs/ROUTING.md). Builds before 0.1.1 reject a rules.json that has the key, so update first.
- Pending as in 0.1.0: the second company (s1) scenario; `live` against a real box; the manual check of a failed job's log opened from its notification. The probe and the destination card do not show missing programs yet.

## 2026-10-29 - release 0.2.0

Optional log streaming, the Run report window, and no Open log button on a queued job. Details in the two entries below. Builds before 0.2.0 ignore the `log_sinks` key in config.json, so update first.

## 2026-10-29 - log streaming (0.2.0)

- Optional streaming of every run's output to Loki, Datadog or Elasticsearch/OpenSearch, several sinks at once (Settings > Log streaming, `rmj sinks`, docs/LOG-STREAMING.md). Each sink names its tenants or `all`; repo, branch, agent and destination travel with every line.
- A disk spool per sink holds what is not yet ingested and drains empty (256 MB and 7 days at most, kept while the sink is paused, backoff and `Retry-After` honoured, rejected batches set aside). A run never waits more than 3 s for a sink.
- A glyph in the panel header shows streaming is on (teal) or a sink is behind (amber). Keys are in the Keychain. GitHub runs are streamed only for failed jobs, once archived.
- Checked: acceptance tests by Codex (42 across config, format, spool, drainer, pipeline, streamer); `scripts/sinks-check.sh` streams a 650-line `rmj run` to local Loki and Elasticsearch receivers. Datadog is pinned byte for byte by unit tests, not by a live receiver (its intake host is fixed). Codex review: docs/reviews/log-streaming-2026-10-29.md (4 P0 and 6 P1 fixed or accepted with reason, the rest listed open). `scripts/check.sh` 394 tests, `sinks: ok`. Second round (security persona, adversarial QA): docs/reviews/log-streaming-2026-10-29.md. Also: Open log is hidden for a queued job. Not run: `perf` with sinks on, a real Loki/Datadog/Elasticsearch account, the Keychain read by the installed CLI.

## 2026-10-29 - run report window

- The Log button (and a notification's Open log) now opens a Run report window, like Settings, instead of the log in another app. Left: result, where, timing and resources of the run (exit codes, queue wait, sync, run, avg CPU and memory, clock offset) and log counts. Right: the log with line numbers, lines colored by meaning (commands, errors, warnings, passes), search, All/Errors/Warnings filter, Copy log, Reveal; a running job's log follows live.
- Terminal colors are stripped before display (logs are untrusted text), so colors come from what a line says (`LogClassifier`), not from the tool's own escapes.
- Model: `RunReport`, `LogDocument`, `LogClassifier` in RMJCore; acceptance tests by Codex: `RunReportAcceptanceTests` (13).
- Open: the report is shown for the ledger's data only; box jobs have no CPU and memory yet.

## 2026-10-29 - release 0.3.0

- Update in About now installs the new release in place, like MacMax and Bton: it runs the installer bundled in the app, quits RMJ and reopens it. A failure is shown in About and written to `~/.rmj/update.log`. Before, the button opened the release page.
- A glowing "Star on GitHub" button in the panel footer stars danieltamas/runmyjob with your own `gh` account, shows "Starring..." while it works, and is gone for good once starred (remembered as `starred_repo` in config.json, no check after that). It shows only when `gh` is logged in and the repo is not starred yet; it has no close button.
- The footer's poll ages use the GitHub mark and a server glyph instead of words.
- A run report for a job that printed nothing says so instead of showing an empty pane.
- Checked: acceptance tests by Codex for the star logic (`RepoStarAcceptanceTests`, 6); `scripts/check.sh` 400 tests. Not verified: the in-place Update replacing a running install from an older build, the star click against GitHub from the installed app.

## 2026-10-29 - release 0.5.0

- Jobs on a box run in a container, so a program they need belongs in the image, not on the box. `requires` (rules.json destination key) now means programs every image used there must contain; Setup and the probe check it by running the image and fail with `missing in rx-rust: zsh`. The host check from 0.1.1 is gone: the box needs docker, rsync, ssh and bash only. It was wrong: remote tests failed with exit 127 because `rx-rust` had no zsh, while the host had it.
- RMJ ships two toolchain images, `rx-rust` and `rx-node` (node and bun), both with bash, zsh, git and jq. Setup labels each build with the SHA-256 of its Dockerfile and rebuilds an image whose Dockerfile changed or that has no label, so a fix in RMJ reaches every box on its next Setup. The destination card shows each image with what it holds and what it lacks.
- Every box job now runs with `--cap-drop ALL`, `--security-opt no-new-privileges`, `--pids-limit 4096` and the box user (`--user @box`, resolved on the box). A rule can opt out with `"hardening": false`; a profile's own `user` still wins. Builds before 0.5.0 reject the `hardening` key.
- Jobs on a box have average CPU and memory in the Run report and in the log stream's closing line, like local jobs: the box script gains a `stats` command and RMJ reads it every 10 s while the log streams. A run shorter than 10 s has no reading.
- The "Star on GitHub" button no longer has a dismiss state; an old `star_dismissed` key in config.json is ignored.
- Verified on ai-gamerina-eu: Setup rebuilt rx-rust through the fingerprint (`rebuilt: its Dockerfile changed`) and `tools in rx-rust: bash, zsh, git, jq, cargo, just present`; `rmj run -- cargo check` on the axon repo compiled in the hardened container (uid 1000 writes `target/`). rx-node built and checked locally in docker.
- Not verified: rx-node on a real box (s1 untouched); a box whose ssh user is not uid 1000; the box CPU/memory reading on a job longer than 10 s.
- Not on a box: Swift packages that import AppKit, SwiftUI, `os`, CryptoKit or SystemConfiguration (Bton, MacMax, RMJ) need the macOS SDK and stay on the Mac.

## 2026-10-30 - release 0.6.0

- RMJ now ships four toolchain images: `rx-rust`, `rx-node`, `rx-python` (python 3.12, uv, pytest) and `rx-go` (go 1.23), each with bash, zsh, git and jq. Setup builds them on a box and checks their tools like the other two. A rule can still name any other Docker image.
- The images run as the box user's own uid: HOME and the Go and uv caches sit in /tmp so a box user other than uid 1000 can build.
- Verified: both new images built locally; `go test` and `pytest` pass inside them as uid 4321; scripts/check.sh green (433 tests); Codex review in docs/reviews/images-python-go-2026-10-30.md.
- Not verified: Setup building rx-python and rx-go on a real box (ai-eu-1, s1).
- README rebuilt around where builds run and the self-hosted runners, with new screenshots from the app itself.

## 2026-10-30 - release 0.6.1

- Fix: the tree sync no longer deletes a box's own files (`.rmj-worktree`, `.rmj/exec`) when this Mac's rsync is openrsync, the system one on recent macOS, which ignores the protect rule. With openrsync the sync now skips `--delete-excluded`, so excluded names are left alone on the box. With Homebrew's rsync nothing changes. This was why RMJ's own CI failed on every release commit since 0.2.0; it passes now.
- Two timing-sensitive tests (the load recorder's first sample, the log sink's bounded finish) no longer fail on a loaded machine; the product code behind them is unchanged.
- Verified: scripts/check.sh green (433 tests) and RMJ's own GitHub CI green on the fix commit.
- Not verified: a real box sync from a Mac without Homebrew rsync.

## 2026-10-30 - release 0.6.2

- The Images list on a box's card no longer shows everything Docker has (redis, postgres, nginx...). It lists the `rx-*` images, the images your rules send to that box (including a rule's profile image) and the runner stack's images, and ends with "plus N other images on this box".
- Existing `runner-*` containers on a box are still recognized: RMJ's runner stack is the same compose stack, found by container name.
- Verified: scripts/check.sh green (441 tests); Codex review in docs/reviews/box-images-list-2026-10-30.md.
- Not verified: the card on a real box after the update (the next probe fills it).


## 2026-10-30 - U14 agent runs (`rmj agent run`)

- `rmj agent run [--to box] [--require-box] [--unattended] [--timeout 30m] -- "<prompt>"` runs Claude Code on a box with
  the Mac's own login and brings the result back as a branch `rmj/agent/<job id>`; the working tree, its index and HEAD are
  never touched. Design and measurements: docs/AGENTS-ON-BOXES.md (the same read-only task: 9-10 CPU-seconds on the Mac,
  0.23 on the box, wall time equal or better; six at once 66 CPU-seconds locally against 1.5).
- Credentials: only the access token goes to the box (refresh token stays in the Keychain), over ssh stdin to tmpfs, into the
  container's memory, removed at run end, on failure and on cancel. Under 10 minutes of lifetime falls back to the Mac with
  `claude login expires soon`.
- Tests: Codex wrote 4 acceptance suites (engine, branch, command, hardening); fixture problems went back to Codex with
  evidence (probe lacked the image, state walker counted git objects). Full suite and `scripts/check.sh` green.
- Codex review: docs/reviews/u14-2026-10-30.md. Round 1 had 4 P0 (git filters on the import, credentials landing on the
  container disk, token not redacted, secret directory reuse), 5 P1, 5 P2; all P0 and the fixable P1/P2 are done, the rest
  is listed there with reasons. Round 2: 0 P0, 1 P1 (raw token in the box's own log when the agent prints it).
- Live, `ai-gamerina-eu`: a throwaway repo with a gamerina remote, task "fix add() and add a docstring": exit 0 in 13 s wall,
  0.38 CPU-s on the Mac, branch with exactly the two-line change, checkout unchanged, no `rmj-*` directory left in /dev/shm,
  no `sk-ant` string in the box logs or in `~/.rmj`. Found live: `--to` skipped the rule and so the image ("no container for
  this rule"); fixed.
- Follow-up, same day: kill deadline after TERM, a size cap on the returned tree, a check that no other run took the checkout
  before the pull, and a root commit for an unborn HEAD. Re-run live, 468 tests green.
- Still open: the box's own log keeps a token the agent prints, a run past a real token expiry, Codex agent runs, an egress
  allowlist, agent slots.

## 2026-10-30 - U14 follow-ups: Codex, egress, slots, visible logs

- `rmj agent run --harness codex`: Codex with the Mac's ChatGPT login (access and id token; the refresh token is blanked,
  because Codex does not read a login without the field and a blank one cannot refresh anything), image `rx-codex`.
- Egress: agent containers sit on the internal docker network `rmj-agents` and reach only the vendor hosts through the box's
  `rmj-egress` proxy (one proxy, allowlist is the union of the hosts any harness asked for, read per connection). Live:
  direct HTTPS fails, a host off the list is refused, api.anthropic.com answers, Claude and Codex both work through it.
- Agent slots: `agent_slots` per destination (default 2, 1..16). Live, three runs on one repo: the third waited for "an agent
  slot", all three results came back as separate branches with only their own file.
- Log visibility: the box runs Claude with stream-json and the Mac shows the agent's messages and each tool call as they
  happen (Run report, panel log, archive); before only the final reply showed. The redactor no longer holds back the length
  of the longest secret, only a tail that could start one.
- The box log redacts login tokens (live: the agent echoed a token-shaped string, `[redacted]` in the box's own log, none raw).
  The staged login destroys itself after 10 minutes if the run never starts. The waiter keeps the checkout locked until the
  Mac has pulled the result, so a queued run cannot sync over it (found live: the second of two queued runs lost its result).
- Login lifetime must cover the task's timeout (at least 10 minutes), checked again after the queue and the sync. A dead token
  fails fast in the container (exit 1, "OAuth access token is invalid"), checked live.
- A failed import is a ledger event on the job and exit 4; the row stays `done` (the ledger cannot reopen a settled row).
- Codex review round 3 (docs/reviews/u14-2026-10-30.md): 4 P1, 4 P2; all fixed.
- Agent containers run with `--log-driver none` and are attached by the waiter, so docker never keeps the output: the only
  copy is the redacted one (live: an echoed token-shaped string, none raw anywhere; cancel still removes the container).
- Verified: 484 tests, `scripts/check.sh` ok.

## 2026-10-30 - release 0.7.0

- New: `rmj agent run` runs Claude Code (or Codex with `--harness codex`) on a box with your Mac's own login. Only a short-lived access token travels, over ssh to the box's memory; the refresh token never leaves the Mac. The result comes back as a git branch `rmj/agent/<job id>`; your checkout is not touched.
- The agent's container reaches only its vendor's hosts, through a filtering proxy on the box. Each box runs at most two agent runs at once (`agent_slots` per destination, 1 to 16); the others wait for a slot.
- You can watch the agent work: its messages and every tool call stream into the Run report, the panel log and the archive as they happen. Login tokens are redacted in the box's own log.
- A run keeps its checkout locked until the Mac has pulled the result, so a queued run can no longer sync over it.
- A login that would expire before the task's timeout falls back to running on the Mac and says why; a dead token fails fast.
- Verified: 484 tests, scripts/check.sh green; Codex review rounds in docs/reviews/u14-2026-10-30.md; live on a real box with Claude and Codex, three queued runs, cancel and timeout (exit 124).
- Perf gate not met cleanly: `scripts/perf.sh 600` on the owner's live app read idle 0.44% and 0.54% (budget 0.4%) with the panel open and other agents' jobs running; streaming 0.60% and 0.75% (budget 2%). An isolated instance (empty home, panel closed) idles at 0.01% over 300s. No idle-path code changed since 0.6.2. A clean run with the panel closed is still to do.
- Not verified: the registry ping and the cask pin for this release (run after publishing).

## 2026-10-31 - U15 box sensors

- Destinations cards show the box's own sensors from the existing probe: CPU busy, memory used, load, disk used, download and upload as tiny icon chips, uptime, swap when in use, and temperature and fans where the kernel exposes them. Open, each is a tile with a sparkline of the last probes, plus the system kind (bare metal, VM, WSL, container) and CPU and memory pressure.
- Nothing is installed on the box: six more read-only steps in the one ssh call (`systemd-detect-virt`, `/proc`, `/sys`). `ai-gamerina-eu` is WSL2 and exposes no temperature or fan files, so it shows the software chips only (checked live: `wsl`, counters, PSI; hwmon empty).
- Rates (CPU busy, network) are computed on the Mac from two probes; a reboot voids the interval.
- Codex acceptance tests: 19 (Tests/RMJCoreTests/BoxSensorsAcceptanceTests.swift).

## 2026-10-31 - release 0.8.0

- Destination cards show the box's own sensors: CPU busy, memory used, load, disk used, download and upload as small icon chips, and, when the card is open, as tiles with what each value is out of (24 cores, 36 GB, 1.0 TB) and a sparkline of the last 30 minutes. Uptime, swap in use, temperature and fans (only where the box exposes them) join the tiles. The chips fold away as the card opens.
- Read by the existing probe with six read-only steps; nothing is installed on the box. A WSL, VM or container box shows software sensors only, never an empty temperature or fan slot. CPU and network rates come from two probes and are voided by a reboot.
- Fixed in review: interface names such as `tailscale0` shifted the network counters; container traffic was counted twice (virtual interfaces are now left out).
- Verified: 503 tests, scripts/check.sh ok; Codex review in docs/reviews/u15-2026-10-31.md; probe steps run live on a WSL box.
- Not verified: the idle CPU budget on the owner's live app (0.44% and 0.54% against 0.4% in the 0.7.0 runs, panel open and other agents running); a clean 600 s run with the panel closed is still to do.

## 2026-10-31 - release 0.8.1

- Job and destination cards open and close in one smooth motion. Opening no longer waits two updates to measure the content before moving, and closing no longer pops the action buttons in or leaves a gap behind: the buttons, the spacing and the divider fold with the card. Collapsed job cards are 8 pt shorter (the dead space under the last row is gone).
- Verified: 503 tests, scripts/check.sh ok.
- Not verified: the motion was judged by the owner on the live app for open; the final close change is not yet seen live. The idle CPU budget stays unproven (see 0.8.0).

## 2026-10-31 - Keychain through /usr/bin/security

- Every Keychain read and write now goes through `/usr/bin/security`, so an update of RMJ never asks for access again (the six prompts after re-saving two PATs came from the per-binary trust of an ad hoc signed build). `Keychain.swift` rewritten; public API unchanged; calls without prompts are killed after 5 s and read as denied.
- Verified: `scripts/check.sh` ok, 519 tests, including 10 acceptance tests on a fake `security` (argv, exit codes, no secret in errors, timeout kills the child). Codex review: no actionable findings (docs/reviews/keychain-security-tool-2026-10-31.md).
- Not verified: the real Keychain with the new build. Items written by older builds prompt one last time; re-save the PATs once in this build, update again, and expect no prompt.

## 2026-10-31 - stuck jobs and runner labels

- A GitHub job could stay `running` in the panel for a day after GitHub had finished it. A poll that saw the run completed while GitHub's job list still said in_progress wrote its "done" marker, and later polls skipped the run. The marker now waits until every job has settled and never hides a row that is still unfinished, so rows stuck like this settle on the next poll.
- New `runner_labels` on a destination (`{"danieltamas/lexito.ro": ["lexito"]}`): extra labels for a target's runner, because the derived one (`lexito-ro`) did not match a workflow asking for `lexito`; those jobs queued with "0 online". Validated in rules.json, applied by the next deploy.
- Verified: new acceptance tests (stale jobs fail on the old poller, pass now; labels). Not verified: the queued lexito jobs running on the box after the deploy.

## 2026-10-31 - burst runners (autoscale)

- Jobs no longer wait behind a fixed runner count. While the app runs, a GitHub job queued 20 s with no idle runner starts a one-shot burst runner on the serving box with the lowest measured load (cap 3 per box, 8 GiB each, load ceiling 0.9); idle ones are removed after 60 s, unregistered ones after 180 s. Adding a box to a target's `runner_targets` adds capacity with nothing else to maintain. Tenants never mix: only boxes that list the target are used.
- Burst runners are `burst-<slug>-<6hex>` containers labelled `rmj.burst`, registered with the target's labels; the PAT travels only as ssh stdin. Actions are in `~/.rmj/logs/scaler.log`, the last one in the footer.
- Verified: 18 acceptance tests (planner, burst commands, round), full suite 548 passed. Not verified: a live burst start on ai-gamerina-eu (network name `gh-runners_ci`, registration with labels).

## 2026-10-31 - release 0.9.0

- Boxes can no longer reach your Mac through ssh: RMJ's connections now refuse agent, X11 and port forwarding even when `~/.ssh/config` enables `ForwardAgent` for that host. A compromised box could otherwise have used your agent while a connection stayed open (up to 10 minutes).
- New boxes are added entirely from the app: the wizard trusts the box's ssh host key itself (shows the fingerprint, refuses a changed key), creates the tenant, creates the home folder, checks every runner target's PAT before adding, and removes the destination again when setup fails. Nothing is edited by hand in `rules.json`.
- Agents' Node commands route like cargo: `npm`, `pnpm`, `yarn` and `bun` test, lint, typecheck and check go through `rmj run` in a classified repo (Claude Code hook and the shims for the other agents). Builds stay local.
- Destination cards: the tenant pill carries the state (no side bar, no status chip), cards are tinted per tenant, a long state no longer pushes the box name out, and a new Disk health tile shows SMART (where `smartctl` runs without sudo), a read-only mount, kernel I/O errors and inode use.
- Settings > Destinations lists what RMJ puts on a box (runner and burst containers, build images, files) and how to use your own image.
- A box that is offline no longer shows its runners as online: the card lists them as "unknown, box offline" in grey, not the last green reading.
- Every GitHub job now says where it ran: the box (or the runner name when the box is not known) on the job card, and a Runner line in the run report. The box is remembered from the runner's registration, so it survives the ephemeral runner leaving GitHub.- New `~/.rmj/runner-extras/<destination>/`: a box's own compose services and Dockerfiles (toolchain image, Postgres and Redis sidecars) are deployed with the stack and kept across deploys. Found the hard way on ai-gamerina-eu: RMJ's bare `gh-runner:2.338.2` replaced the fleet image carrying lexito's toolchain, and the stack sync and orphan removal deleted its sidecars and the musclery runner. Use a distinct image tag per toolchain.
- Autoscale (burst runners), runner labels, the stale-job fix and the Keychain rewrite above ship in this release.
- Verified: 575 tests, scripts/check.sh ok; Node routing checked with `rmj guard` in a classified repo; lexito runner and sidecars redeployed on ai-gamerina-eu and registered. Not verified: the Disk health tile on a live card, a live burst start, the box going down during the first deploy (cause unknown).

## 2026-11-01 - box streams (U16, unreleased)

- Boxes are no longer probed every 30 s: each keeps one ssh session that prints a small frame every 10 s (sensors, load, memory, disk), docker every 60 s, slow checks every 5 min. A box that goes quiet for 30 s turns grey on its card, with its last readings kept and dated ("as of HH:mm"); capacity, sensors and runners all go grey, not only the state chip.
- Cost measured live on ai-gamerina-eu (ssh over RMJ's mux socket): 29 light-tier frames at a 1 s interval cost 0.49 s of box CPU in total, about 17 ms per frame; the full loop with docker, SMART and the rest at 1 s / 2 / 3 turns cost 0.8 s over 20 s. The same light snippets printed the same values as the old commands on debian (dash) and alpine (busybox).
- Found while testing: the frame cutter took `@@clockend` for a new frame start and dropped every frame; fixed (match `@@clock ` with its space). One acceptance test contradicted another (`"nc "` matched inside `rsync `): returned to Codex, now a word match.
- Verified: 606 tests and scripts/check.sh ok. Not verified: the power-off scenario with the app open (card grey within 35 s) and the app's CPU over ten minutes; Secretive refused a fresh ssh from this session so only the existing mux socket was used.
- Found on first live run: launched from the menu (no terminal), the app called Tailscale's own binary, which answers "The Tailscale GUI failed to start" and read as "tailnet down" for good. It now calls the installed `tailscale` wrapper first. Also: boxes reconnect as soon as the tailnet shows them online instead of waiting out the backoff, and callers that find the tailnet cache old share one `tailscale status` read (5 boxes used to start 5 at once). Verified: the installed app started under a bare environment (`env -i`) opened all 5 box streams within 40 s.

## 2026-11-01 - tenants (U17) and live sensors (U18), unreleased

- Settings > Tenants lists every tenant with its owners, repos and boxes; a tenant with two or more boxes is marked a group. Each tenant gets a colour and a pattern (none, stripes, dots) with width, size, angle and scatter, shown live in a preview and drawn over its box cards; a tenant with no colour keeps the hue its name gives it. Stored as `tenants.<name>.style` in `rules.json`, checked on load.
- The order of a group's boxes is `tenants.<name>.order`, moved with the arrows in the Tenants pane. A rule that lists box3, box1, box2 for that tenant tries box1, box2, box3: the tenant's boxes keep the places they hold in the chain and take the listed order; boxes not listed follow; `local` still ends the chain, the tenant deny is unchanged.
- A job that ran on this Mac because no tenant claims its repo shows a dashed "Run remote" chip; it lists the tenants that have an enabled box and adds `owner/name` to that tenant's repos, so the next run can go to its boxes. A tenant that has the repo already, or another tenant that claims it, is refused without touching the file. Remote jobs also carry a server icon on their location chip.
- Live sensors: while the panel or Settings > Destinations is on screen the boxes report every 2 s (docker still every 60 s, slow checks every 5 min), and the loop wakes on each frame, at most once a second. Five seconds after both close, back to 10 s. A pace change restarts the ssh session on the same mux connection, no backoff.
- Settings > Destinations lists the tailnet from the box streams' own readings instead of probing every machine again, which was the minute-long wait.
- Process: tests by Codex (`TenantStyleAcceptanceTests`, `LiveSensorsAcceptanceTests`). Two of them were wrong and went back to Codex with the evidence: a raw string that ended inside the JSON, and a check for a `tools` section the script only has when a box lists programs or images. The local-termination test fixed the reading of the order rule (order the whole written chain, then cut at `local`). 626 tests and scripts/check.sh ok.
- Not verified yet: the new panes in the installed app, the 2 s pace measured live (timestamps) and the app's CPU while live.

## 2026-11-01 - agent sessions and model (U19), tenant removal, unreleased

- `rmj agent run` takes `--model <name>`, and `--session-id <uuid>` / `--resume <uuid>` (Claude only) so a caller such as Bton can continue a conversation on a box. Transcripts live in `~/rx/.sessions/<key>` on the box (mode 700, pruned after 14 days); the login stays in the container's tmpfs.
- Settings > Tenants: each tenant is a collapsed card (colour mark, name, what it holds); one opens at a time to edit. "Remove tenant" asks twice and is refused while a box or rule still names the tenant.
- Process: tests by Codex (`AgentSessionAcceptanceTests`); Codex review in docs/reviews/u19-2026-11-01.md (P1 transcript may hold a login the agent printed: accepted and documented; P2 tenant in the session key: not applicable). 641 tests; scripts/check.sh failed once under load and passed on rerun.
- Not verified: the live `--session-id` then `--resume` run on a box (blocked: the Mac's Claude login expires soon, so `--require-box` refuses), and the Tenants pane in the installed app.

## 2026-11-23 - box stream stops flooding the host audit log (unreleased)

- Problem: s1-digitap-eu runs auditd with `-a always,exit -S execve -F auid!=-1 -F key=audit-wazuh-c` (every exec of any login session, not only root; a uid 1000000 exec is in the log too). The 2 s light tier started date x2, sleep, df, tail per turn: 2410 EXECVE records in 10 minutes.
- Change: on bash 5 the light tier starts no process (`$EPOCHREALTIME`, `read -t` on a coprocess for the wait, `df` every 5 min with the answer replayed). Heavy tier: one `docker ps`, no `head`, version replayed. Rare tier: rsync/nproc/osname/virt read once per session, tools replayed twice in three, disk health without awk/grep helpers, disk list once. The ssh launch runs `bash -c` where bash exists; other shells run the same script with the old programs. Protocol, 2 s cadence and section names unchanged.
- Not done on purpose: a non-root probe user and a sudoers rule. The rule logs every login session (auid), so the user would not lower the count, and the acceptance tests forbid `sudo` in the script.
- Measured on s1 (own ssh session, counted by audit session id): 10 min 100 records, then 70 after trimming (old: about 2400). One minute old vs new: 205 vs 40, 30 frames and the same sections each. 291/291 frames parse with the app's parser.
- Open: 70 > 50. Remaining: docker ps + stats every 60 s (20), smartctl 8, plugin loads 4, tools 4.
- Not run: swift test / check.sh (release only). The acceptance tests for the script text were read, not run.

## 2026-11-27 - GitHub watch list starts from the boxes, not from tenant owners (unreleased)

- Problem: `watchedRepos()` listed every repo of each tenant `owners` org (Gamerina 796, Digitapeu 83, danieltamas 15) and polled all 894, one x86_64 `gh` under Rosetta per call: 51 `gh` processes in 30 s, RMJ near the top of Activity Monitor's energy list. Only kazu had self-hosted jobs in the last 30 days.
- Change: watched = explicit repos and globs, repo-scoped `runner_targets`, repos with self-hosted `gh-` jobs in 30 days, and repos a box's runner was seen working for. The box stream's heavy tier gains `runnerjobs`: new `Runner.Worker` pids from `/proc` with builtins, then up to two `timeout 8 docker exec` per turn reading `<repo> <run id>` from `_diag/Worker_*.log` (1 MB / 4000 lines, validated in the container, printf). The poller keeps a sighting only when that destination's `runner_targets` name the repo or its org (100 at most, dropped on a 404); a new run is polled at once.
- Box check (host-gamerina, dash): the generated snippet read `danieltamas/kazu 46020620866`, the ledger's running job; runners without a worker log went to one retry.
- Measured after `install-from-source.sh`, 5 min after launch, 2 min sample: 2 `gh` processes (was about 100 a minute); RMJ 3.5% CPU in a 5 s `top` sample.
- s1 audit: container processes have no login auid, so the rule logs only `timeout` + `docker` on the host: 0 records per turn without a new job, 2 per job (estimated, not counted live).
- Review: Codex, 2 rounds, `docs/reviews/watch-from-boxes-2026-11-27.md`; all P1/P2 fixed except the accepted limit: an org repo that never used a runner is not seen until a runner picks its first job.
- Acceptance tests by Codex (hashed): GitHubPollerAcceptanceTests (watch list), BoxStreamAcceptanceTests (heavy tier), new RunnerJobSightingAcceptanceTests. Not run: release only.

## 2026-11-27 - self-hosted jobs name the box that ran them (unreleased)

- Problem: every runner job was `self-hosted` with no destination. `store` names a box from GitHub's runner list (org list is 403 for our token) or from `runner_registration` (only runners RMJ registered); the fleet's runners are in neither.
- Change: the runner-job read also reads `agentName` from the runner's `.runner` in the same `docker exec` (`<repo> <run id> <runner>`). `GitHubPoller.noteRunners` records the name in `runner_registration` under that destination when the destination serves the repo (runner_targets plus the tenant deny) and fills a stored job of that runner. A name claimed by two destinations names neither and clears the jobs it was given. GitHub's own runner list still wins.
- Box check: the in-container read ran under dash in `runner-gamerina` on ai-gamerina-eu and printed `Gamerina/rmj-smoke 46069754544 827912451bf0-1795814613` (`.runner` starts with a BOM).
- Live: installed from source, dispatched `Gamerina/rmj-smoke` at 21:47:56Z; the box reported the runner at 21:49:07Z and the job row read `running | ai-gamerina-eu | ai-gamerina-eu | 827912451bf0-1795814613`.
- Tests: Codex wrote RunnerAttributionAcceptanceTests (hashed); 86 tests in the 14 affected suites pass. Full suite not run (release).
- Review: Codex, 2 rounds, `docs/reviews/runner-attribution-2026-11-27.md`; 4 P2 fixed, 1 P2 declined with reason (GitHub's runner list stays authoritative).
- Not done: past rows stay `self-hosted`; runner_registration gains one row per ephemeral runner (no pruning, as before).
