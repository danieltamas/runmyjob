# Review: missing programs go into the image (2026-11-29)

Codex, read-only, two passes over the uncommitted tree. Acceptance tests: Codex (`Tests/RMJCoreTests/ImageExtrasAcceptanceTests.swift`).

## Pass 1

P0 Sources/RMJCore/Ops/ImageRecipes.swift:27 A trailing backslash passes validation. An install line ending in `# \` absorbs the generated `USER rx` into the RUN command's comment, successfully building an image whose default user remains root. Jobs with `hardening: false` then run as root instead of the shipped user.

P0 Sources/RMJCore/Ops/MissingProgramRecorder.swift:38 The new automatic writer can overwrite concurrent app edits: RulesStore.save checks the fingerprint before creating and renaming its temporary file, without locking. Both writers can pass against the same bytes, then the recorder's whole-file rewrite silently discards the app's changed routing, mounts or other settings.

P1 Sources/RMJCore/Ops/ImageRecipes.swift:37 The catalog is treated as a complete inventory of installed executables. For example, `requires: ["npm"]` on rx-node previously passed its probe, but now becomes an unknown recipe and fails Setup even though the shipped Node image contains npm.

P1 Sources/RMJCore/Ops/ImageRecipes.swift:17 The pnpm/yarn and bun recipes assume corepack/npm already exist. Adding `rx-rust:pnpm` or `rx-go:bun` therefore produces a failing build on those shipped images; Rebuild image also suppresses the install-line prompt because a built-in recipe exists.

P1 Sources/RMJ/DestinationActions.swift:74 Rebuild image invokes the full destination repair, including runner deployment. On a destination with both roles and changed stack files or credentials, this executes compose build/up and can recreate runners, despite the confirmation explicitly promising that runners are not touched.

P1 Sources/RMJCore/Ops/MissingProgramRecorder.swift:35 Recording a missing executable from a profile-selected image does not make that image visible to repair. Both the probe and Setup use Rules.images(for:), which collects only explicit rule.image values; a profile-only rx-node job can record `rx-node:uv` while the card never checks it and Setup never rebuilds it.

P2 Sources/RMJCore/Ops/DestinationSetup.swift:143 Recording an unknown-program failure does not stop the image's build. Execution falls through and can replace the existing tag with a Dockerfile containing only the recognized extras, publishing a partially configured image even though this image's Setup step has already failed.

P2 Sources/RMJCore/Ops/DestinationSetup.swift:130 An unreadable Dockerfile suppresses both extra resolution and fingerprint comparison. If the image already exists and its executable checks pass, Setup reports ready even when an install recipe changed and was never applied.

P2 Sources/RMJCore/Ops/MissingProgramRecorder.swift:31 The destination is reloaded by name without checking the job's original tenant or peer ID. If that name is reassigned to another tenant's box while a job runs, the old job's exit-127 output writes requirements into the replacement box's configuration.

P2 Sources/RMJCore/Ops/MissingProgramRecorder.swift:16 The watcher truncates incoming output before searching it. A chunk containing `exec: uv: not found` followed by more than 4096 characters loses the diagnostic entirely, so recording depends on how the transport divides identical job output into chunks.

## Pass 2

P0 Sources/RMJCore/Ops/ImageRecipes.swift:30 Heredocs bypass the backslash fix: `apt-get update && apt-get install -y zip <<'USER rx'` passes validation. As the final extra, it makes BuildKit consume the generated `USER rx` as the heredoc terminator, leaving the image's default user root; jobs with `hardening: false` then run as root. [BuildKit parser](https://github.com/moby/buildkit/blob/master/frontend/dockerfile/parser/parser.go).

P2 Sources/RMJCore/Ops/ImageRecipes.swift:40 Deduplication happens before recipe resolution. With `requires: ["mytool", "rx-node:mytool"]` and an install line only for `rx-node:mytool`, the plain entry marks the program seen and the scoped recipe is skipped. Setup keeps reporting it missing; Rebuild image also skips prompting because that scoped install line already exists.

P2 Sources/RMJCore/Ops/MissingProgramRecorder.swift:36 Checking only peer ID still permits cross-tenant writes when the same destination and peer are reassigned from acme to globex during a job. The old acme job's exit-127 output adds requirements to the now-globex configuration because the original tenant is never checked.

P2 Sources/RMJ/DestinationActions.swift:55 The rebuild action binds only to the card's name. If that name is reassigned to another peer while confirmation is open, it loads the replacement configuration, copies the old card's missing programs into it, and builds on the replacement box without checking peer or tenant identity.

P2 Sources/RMJCore/Ops/DestinationSetup.swift:143 An unreadable shipped Dockerfile still suppresses fingerprint comparison and extra generation. If the existing image passes executable checks, Setup reports ready even when a changed install recipe was never applied.

## Disposition

Fixed: every P0 and P1 of both passes, and the P2 findings on the unknown-recipe fall-through, the watcher truncation, the scoped-entry order, the peer id and tenant checks (job path and card button). Not fixed on purpose: an unreadable shipped Dockerfile makes Setup skip the extras (a broken install; a missing image already fails Setup). A heredoc, a trailing backslash and any non-ASCII text are refused in an install line.
