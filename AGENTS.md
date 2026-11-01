# Repository Guidelines

## Project Overview

This repository manages x86_64-linux NixOS machines with Clan. Dependencies are pinned in `flake.lock`; see `README.adoc` for architecture and usage.

- `flake.nix`, `Makefile.toml`, `.editorconfig`: development tools, verification tasks, and formatting settings.
- `clan.nix`: inventory, tags, and service assignments.
- `modules/`, `clanServices/`: shared settings, service accounts, and role-based services.
- `machines/<name>/`: hardware and machine-specific configuration, imported through `configuration.nix`.
- `sops/`, `vars/`: encrypted secrets and Clan-generated data.

## Constraints

- Preserve unrelated files and existing uncommitted changes.
- Never commit plaintext secrets or decrypted output.
- AI agents must not run `clan machines update`, any `clan vars` subcommand, or equivalent deployment, provisioning, or secret-management operations. The user performs these manually; provide instructions instead of requesting execution approval.
- Obtain approval for other destructive or external actions; do not request approval again within an authorized scope.
- Do not weaken tests or acceptance criteria. Resolve conflicts with documented invariants before changing behavior; update documentation when an authorized change revises an invariant.
- Do not automatically commit or push.

## Workflow

Before editing, inspect Git status, diffs, and relevant history. Read applicable instructions, `README.adoc`, and `CONTRIBUTING.md` if present. Confirm the requested outcome, affected machines, and acceptance criteria; run baseline checks when useful.

Keep changes focused and follow existing interfaces and naming: `nixos-keishis-*` machines and hyphenated filenames. Prefer `lib.mkDefault` for overridable defaults; preserve shell quoting and `set -euo pipefail` conventions. Keep formatting rules in tool configuration, not prose.

Update affected documentation and tests. Separate pre-existing failures from new failures and report unrelated issues without expanding scope.

## Verification

From the repository root, enter the development shell and run both tasks after every change, including documentation changes:

```sh
nix develop
makers fmt
makers check
```

`makers` is cargo-make's standalone command. `Makefile.toml` defines formatting, syntax, ShellCheck, flake evaluation, and whitespace checks. Shfmt reads `.editorconfig`; avoid overriding it with parser or printer flags such as `-ln` or `-i`.

For configuration changes and before deployment, build each affected machine:

```sh
makers build <machine>
```

For agent-sandbox behavior changes, build its packages and run `prepare.sh` and `integration.sh` in `machines/nixos-keishis-calc-serv/agent-sandbox/tests/` with Bash. Follow prerequisites in the scripts; preparation tests require a non-root Linux user. Report missing generated data or secrets as blockers requiring manual preparation.

## Completion and Handoff

Review the final diff and actual verification output. Report changes, commands, results, limitations, and next actions; distinguish passed, failed, not-run, and blocked checks. Incomplete required verification means partial verification, not full completion.

Provide target machines, prerequisites, commands, and expected results for pending manual operations. Claim deployment or host verification only with user-provided evidence. Remove task-created temporary artifacts without discarding existing work.

Use descriptive commit subjects. PRs should state purpose, affected machines, behavior changes, verification, limitations, and relevant issue links. A clean handoff does not require an empty Git diff.
