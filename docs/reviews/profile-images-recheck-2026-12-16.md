P1 Sources/RMJCore/Ops/ImageDockerfiles.swift:20 - Directory mapping still collides - `team/node` and `team_node` both map to `image-team_node`. Saving either overwrites the other's Dockerfile. `rx-image-node` and `node` also collide.

P2 Sources/RMJCore/Ops/RunnerImages.swift:66 - Setup treats any tag as satisfying an untagged reference - With only `node:20` installed and `node` routed without a user Dockerfile, Setup reports ready while the card and router correctly report `node:latest` missing. DestinationSetup.swift:161 repeats this for rx images.

P2 Sources/RMJ/DestinationsTab.swift:134 - Prefix matching selects the wrong Dockerfile - With both `node` and `node:20` routed, pressing Edit Dockerfile on `node:20` opens the untagged `node` recipe because it sorts first.

P2 Sources/RMJ/DestinationActions.swift:42 - Toolchain repair depends on successful runner-stack rebuild - An rx-only destination without `infra/gh-runners` fails the compose command and never reaches toolchain repair.

P2 Sources/RMJ/DestinationActions.swift:44 - The combined rebuild loses the originally confirmed destination identity - If rules reassign the destination name during the compose build, repair reloads the replacement peer and rebuilds it without confirmation.

P2 Sources/RMJCore/Ops/ImageDockerfiles.swift:11 - The lowercase-only validator excludes valid Docker tags - A routed `team/node:RC1` is silently omitted from Setup and the card's editable images, even when missing.

VERDICT: fix first