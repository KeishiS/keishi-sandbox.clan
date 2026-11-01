# Repository Guidelines

## Project Overview

This repository manages the owner's x86_64-linux NixOS machines with Clan, Nix, and Bash.
Dependency versions are pinned in `flake.lock`.

- `flake.nix`: dependencies, development shell, and formatter.
- `.editorconfig`: editor defaults and shfmt settings.
- `clan.nix`: machine inventory, tags, service roles, and assignments.
- `modules/`: shared configuration and service accounts.
- `clanServices/`: role-based NFS and Kanidm services.
- `machines/<name>/`: hardware and machine-specific configuration; n100's `caddy/index.html` is the static public page.
- `sops/`, `vars/`: encrypted secrets and Clan-generated data.

## Hard Constraints

- Preserve unrelated files and existing uncommitted changes.
- Keep shared settings in `modules/`, assignments in `clan.nix`, and machine-specific imports in the machine's `configuration.nix`.
- Never commit plaintext secrets or decrypted output. The user updates generated data manually through the corresponding Clan workflow.
- AI agents must not execute `clan machines update`, any `clan vars` subcommand (including checks), or equivalent deployment, provisioning, and secret-management operations through other commands or tools. These are manual user operations. Prepare instructions and report prerequisites instead of requesting approval to execute them.
- For other destructive operations or external effects, obtain approval and honor already approved scope.
- Do not weaken tests or acceptance criteria to obtain passing results. Resolve conflicts with documented invariants before changing behavior. When the requested scope includes changing an invariant, update its implementation and documentation together.

## Quick Start

Run commands from the repository root with Nix and flakes enabled.
`nix develop` opens the x86_64-linux development shell with the Clan CLI, shfmt, and ShellCheck.
There is no application development server.

The user manually deploys with `clan machines update <machine>`
after the checks described below and performs any required `clan vars` operations.
AI agents edit repository files, run local verification, and prepare the manual procedure.

## Documentation

Read `README.adoc` for architecture, shared settings, and basic operations.
Inspect the configuration and tests for the affected machines and services to confirm current behavior.

## Startup and Work Rules

1. Inspect the working directory, Git status, diff, and relevant recent commits.
2. Read applicable instructions, relevant documentation, and `CONTRIBUTING.md` if present.
3. Identify the requested outcome, affected machines, constraints, and acceptance criteria. Run relevant baseline checks as needed.
4. Implement bounded changes, verify them, and review the diff. Record existing failures separately; report unrelated issues without silently expanding scope.

Follow existing interfaces and naming.
Use `nix fmt` for Nix formatting and `shfmt` for shell formatting. Keep editor defaults and shfmt settings in `.editorconfig` rather than duplicating formatting rules in prose. Nixfmt defines the canonical Nix format.
Use `nixos-keishis-*` machine names and hyphenated filenames. Prefer `lib.mkDefault` for overridable shared defaults. Preserve shell quoting and existing `set -euo pipefail` conventions.

Update affected documentation and add or adjust tests when needed for changed behavior. Keep sandbox tests in its `tests/` directory with descriptive `.sh` names. No numerical coverage threshold is defined.

## Verification Commands and Selection

Run the first three checks after every task, including documentation-only changes, in the listed order.

| Condition | Command |
| --- | --- |
| Always: format Nix files with nixfmt-tree | `nix fmt` |
| Always: evaluate flake outputs and NixOS configurations without building | `nix flake check --no-build` |
| Always: check diff whitespace | `git diff --check` |
| Optional syntax diagnosis for an individual file | `nix-instantiate --parse flake.nix >/dev/null` |
| Configuration changes and before deployment: build each affected machine | `nix build .#nixosConfigurations.<machine>.config.system.build.toplevel --no-link` |

For shell changes, run `shfmt -w` and `shellcheck --shell=bash` on the affected files from the development shell. Include `.envrc` when changed. Shfmt reads `.editorconfig`; do not pass parser or printer options such as `-ln` or `-i`, which disable that configuration. When changing `.editorconfig` or shell tool versions, check all shell files using the commands in `README.adoc`.

For agent-sandbox behavior changes, build its packages and run these tests:

```sh
nix build path:.#nixosConfigurations.nixos-keishis-calc-serv.config.system.build.agent-sandbox \
  path:.#nixosConfigurations.nixos-keishis-calc-serv.config.system.build.agent-sandbox-prepare \
  path:.#nixosConfigurations.nixos-keishis-calc-serv.config.system.build.agent-home-switch --no-link
bash machines/nixos-keishis-calc-serv/agent-sandbox/tests/prepare.sh
bash machines/nixos-keishis-calc-serv/agent-sandbox/tests/integration.sh
```

Run preparation tests as a non-root Linux user with Bash, coreutils, and util-linux. Integration tests additionally require bubblewrap, Git, findutils, and getent. Provide the user with post-deployment steps to verify service status and affected workflows on the host. Builds and shell tests do not establish hardware or live-service correctness. If verification requires missing Clan-generated data or secrets, report the blocker and the manual preparation steps; do not run Clan operations to resolve it.

## Commits and Pull Requests

History has no uniform commit prefix convention. Use a short subject identifying the component and change. PR descriptions should include purpose, affected machines, behavior changes, actual verification results, limitations, and relevant issue links. Follow the agreed Git workflow; do not automatically commit or push.

## Definition of Done and Handoff

Complete the requested outcome, pass required checks, review the final diff for unintended changes, and update affected documentation. Inspect relevant output and side effects as well as exit codes.

Report changes, commands, results, and remaining limitations. Distinguish passed, failed, not-run, and blocked checks; never infer success from inspection alone. If required verification is incomplete, report partial verification and the next concrete action. Remove unnecessary temporary artifacts introduced by the task while preserving existing work. A clean handoff does not require an empty Git diff.

Separate completed repository changes and local verification from pending manual operations. List the target machines, commands, prerequisites, and expected results for the user. Do not claim deployment, secret preparation, or host verification succeeded without user-provided evidence.
