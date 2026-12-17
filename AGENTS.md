# Repository Guidelines

## Project Structure & Module Organization

`flake.nix` is the entrypoint for all systems and exposes the shared formatter. Put machine-specific configuration in `hosts/` (`nixos-home/`, `nixos-work/`, `hm-cf/`). Keep reusable NixOS modules in `modules/` and reusable Home Manager modules in `home-modules/`. Store application config under `dotfiles/`, helper executables in `bin/`, non-PATH automation in `scripts/`, and ad hoc project dev flakes in `project-flakes/`. Use `docs/` for contributor-facing reference material such as [`docs/macos-permissions.md`](docs/macos-permissions.md).

Treat `hosts/hm-cf/` as macOS-only and currently unused: there is no macOS machine at the moment, and the config is kept only as reference for a future one. Do not change `hm-cf` files, build it, or keep it in sync with Linux changes unless the task is explicitly for a macOS device or macOS-specific behavior.

## Build, Test, and Development Commands

Prefer `just` recipes over ad hoc commands:

- `just check`: run `nix flake check` for repository-level evaluation.
- `just build`: build the current host system to `./result` without switching.
- `just switch`: apply the current NixOS configuration on Linux.
- `just hm-build` / `just hm-switch`: build or switch the standalone Home Manager config (`hm-cf`, currently unused).
- `just format`: run `nix fmt` and format the `justfile`.
- `just format-check`: fail if formatting is not clean.

Use `just --list --unsorted` to discover less common workflows such as `dry-activate` or macOS permission setup.

When running Nix evaluation or build commands directly, lower their CPU scheduling priority with `nice -n 19`, for example `nice -n 19 nix build .#llm-wiki --no-link`. Prefer the same treatment for noisy `just` recipes that mostly wrap Nix builds or checks.

## Codebase Memory

This repo may be indexed by codebase-memory-mcp as `home-felix-nixos`.

Useful commands:

```sh
codebase-memory-mcp cli list_projects '{}'
codebase-memory-mcp cli index_status '{"project":"home-felix-nixos"}'
codebase-memory-mcp cli get_architecture '{"project":"home-felix-nixos","aspects":["all"]}'
codebase-memory-mcp cli search_code '{"project":"home-felix-nixos","pattern":"codex-token-optimization","mode":"compact","limit":10}'
```

Use CBM as an auxiliary index here, not as the main source of truth for Nix semantics. It helps with repo inventory, docs/config search, and TOML/Lua/Bash structure, but does not deeply model Nix module dependencies or option evaluation.

For Nix files, exact options, module wiring, paths, and config values, prefer `rg`, `nix eval`, and normal file reads. If CBM output conflicts with source files or Nix evaluation, source/eval wins.

## Coding Style & Naming Conventions

Nix code is formatted with the flake formatter (`nixfmt-tree`); run `just format` for Nix configuration changes as described below. Follow existing naming patterns: host directories use machine names, reusable modules use descriptive kebab-case filenames such as `desktop-common.nix`, and keep related logic grouped by domain instead of by tool. Match the surrounding file’s indentation and comment style. Prefer small, composable modules over host-local duplication.

## Testing Guidelines

Validation is configuration-focused, with additional shell tests under `tests/` and TypeScript tests alongside Pi extensions.

- Documentation/instruction-only changes: inspect the diff and check referenced paths and commands. Nix evaluation and builds are unnecessary unless configuration or executable behavior also changed.
- Nix configuration changes: run `just format`, `just format-check`, and `nice -n 19 just check`.
- Package or host changes: additionally build the affected package or host. Use `just build` for the current Linux host; `nice -n 19 just hm-build` for `hm-cf` only needs a macOS machine, which is currently unavailable.
- Before handing off `just switch`, `just build` must pass on the final, committed state (`just check` only evaluates; it does not build packages).
- Scripts and extensions: run their relevant existing tests; add focused regression coverage for changed behavior.
- Activation changes: verify the affected behavior when authorized and report the exact command. Building does not verify activation; do not switch a live system merely to satisfy a test requirement.
- Report unavailable or blocked checks; do not claim they passed. After applicable checks pass, broaden or repeat them only for new changes, failures, or a specific unresolved concern.

## Commit & Pull Request Guidelines

Recent commits follow a scoped style such as `hm-cf: Add touch-id support for sudo` or `docs: Move current AGENTS.md...`. Use `scope: imperative summary`, with multiple scopes when needed (`hm-cf,docs:`). Keep commits narrowly focused. Pull requests should state which host or module is affected, list validation commands run, and include screenshots only for UI-facing dotfile changes (Waybar, Neovim, WezTerm, etc.). Link any relevant issue or setup note when the change depends on manual steps.

## Issue Tracking with bd (beads)

This section is locally maintained. Do not replace it with generated onboarding text or session-end git mandates.

- Use `bd` for all issue tracking; do not create markdown task lists or use another issue tracker. Use `--json` for programmatic commands.
- For nontrivial or multi-step implementation work, check `bd ready --json`, reuse a relevant issue or create one with `bd create`, and claim it with `bd update <id> --claim --json`. Small, self-contained fixes (e.g. a one-line config change) do not need an issue.
- Give new issues a clear description, design, and acceptance criteria. Link discovered follow-up work with `--deps discovered-from:<id>`.
- Close completed issues with `bd close <id> --reason "Completed" --json`; update unfinished issues with concrete blockers and remaining work.
- Research, review, and suggestion-only requests do not require an issue unless the user asks to track follow-up work. Check ready work before asking what to work on next.
- Use `bd <command> --help` for command details rather than duplicating the CLI manual here.

## Session Completion

- Research, review, and suggestion-only tasks finish with findings; they do not require repository changes, commits, or git synchronization.
- For implementation tasks, complete applicable checks, update related beads issues, and summarize changes, verification, and any blockers or remaining work.
- Do not automatically commit, pull, rebase, or push at session end. Perform those actions only when requested or required by an explicitly authorized delivery workflow.
- Preserve unrelated working-tree changes. When committing, include only task-owned changes. If an authorized git operation is blocked, report the blocker and repository state rather than forcing it.
