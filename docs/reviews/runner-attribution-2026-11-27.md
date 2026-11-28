# Review: self-hosted jobs name the box that ran them (2026-11-27)

Reviewer: Codex (read-only), 2 rounds. Tests: Codex, `Tests/RMJCoreTests/RunnerAttributionAcceptanceTests.swift`.

## Round 1 (P2=3)

- P2 GitHubPoller noteRunners/store - a workflow can claim an allowed repo with another tenant's runner name; the global name lookup
  then gives that tenant's jobs to the claiming box. Fixed: `store` uses a `runner_registration` name only when its single
  destination `serves` the job's repo.
- P2 GitHubPoller noteRunners - the fill ran even when two destinations claim the name, and COALESCE kept it. Fixed: a name
  registered under two destinations fills nothing and clears destination, location and `github.destination` of the gh- jobs
  with that runner name.
- P2 AppBackground noteRunnerJobs - the dedupe key had no destination, so a second box's conflicting claim was dropped. Fixed:
  the key is destination, lowercased repo, run id and runner.

## Round 2 (P2=2)

- P2 GitHubPoller serves - targets were checked, tenancy was not: `org:acme` on an acme box plus `acme/private` listed under globex
  would let the acme box claim the globex repo. Fixed: `serves` resolves the repo's tenant and applies `Tenancy.denies`. This also
  tightens `noteBoxRepos`.
- P2 GitHubPoller store - the live GitHub runner list can give a destination despite two box claims. Not changed: GitHub's runner
  list cannot be written by a workflow, and its destination is set only when exactly one destination targets that scope. Box
  claims only fill a job GitHub's data leaves unattributed; the authoritative source wins.

TOTAL open: P0=0 P1=0 P2=0 (one declined with reason above).
