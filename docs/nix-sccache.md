# Nix sccache Notes

This repository has a local `my.rustSccache` NixOS module for opt-in Rust
compiler caching. It is useful for large local Rust packages that are built
from source and may need repeated derivation iterations.

The module is intentionally opt-in. Applying sccache broadly to all Rust
packages changes derivation identities and can lose binary cache hits from
substituters. Prefer listing only packages that are expensive and commonly
rebuilt locally.

## User Service on nixos-work

Home Manager defines `sccache.service` in `hosts/nixos-work/home.nix` for
ordinary user Rust builds. It starts with the systemd user manager, runs in the
foreground without idle shutdown, and restarts on failure. It retains the user
cache at `~/.cache/sccache` with the existing `50G` limit. This service does not
manage the separate Nix sandbox servers or their cache below.

Before the first switch, wait for user builds to finish and prevent new ones
from starting, then stop the old auto-started daemon with `sccache --stop-server`.
Keep builds paused until `just switch` has completed and the user service is
running. Otherwise a build can auto-start another daemon and occupy the port
before the service starts. Do not stop the daemon during active builds.

After switching, inspect the service and user cache statistics with:

```bash
systemctl --user status sccache.service
journalctl --user -u sccache.service
sccache --show-stats
```

Use systemd to stop or restart the managed daemon, rather than
`sccache --stop-server`; the latter is a clean exit and does not trigger
`Restart=on-failure`. New compiler invocations can still auto-start a daemon
when the service is stopped.

### Token Guard

When a client disconnects mid-compile (Ctrl+C), sccache 0.18 SIGKILLs its
rustc, and the jobserver tokens that rustc held never return to the server's
pool (mozilla/sccache#2874). Once the pool is empty, every later compile hangs
with no rustc running. `sccache-token-guard.service` runs `bin/sccache-token-guard`:
whenever the `sccache.service` cgroup holds only the server, the pool must hold
one token per CPU, so a shortfall lasting over 1 s gets written back. It samples
every 2 s while idle and every 200 ms while compiles run, so a leak is refilled
about 1-3 s after the last compile ends. Refills show up as
`refilled N leaked tokens` in `journalctl --user -u sccache-token-guard.service`.
Tests: `python3 tests/test_sccache_token_guard.py`.

Fixed upstream in mozilla/sccache#3047 (merged 2026-11-26, after v0.20.1);
remove the guard once the nixpkgs sccache includes it (bead `nixos-5km`).

## Current Cache Location

The local Nix build cache directory is:

```bash
/var/cache/ccache/sccache
```

This path is added to `nix.settings.extra-sandbox-paths` when
`my.rustSccache.enable = true`, so Nix sandbox builders can write sccache
entries there.

## Build nixpkgs Packages With sccache

The `my.rustSccache` module and this repo's package overlay only affect builds
where this repo's NixOS configuration or flake package wrapper is in scope. A
plain `nix build .#llm-wiki` from a separate `~/gits/nixpkgs` checkout will not
automatically use sccache, even if the sandbox can access
`/var/cache/ccache/sccache`. The derivation still needs `RUSTC_WRAPPER` and
`SCCACHE_DIR` set.

For local nixpkgs iteration builds, use the helper script:

```bash
~/nixos/bin/nix-build-sccached llm-wiki -- --no-link --print-build-logs
```

Run it from the nixpkgs checkout. It defaults to importing nixpkgs from the
current directory and wrapping the requested package attributes with a local
overlay.

Multiple attributes can be wrapped in one build:

```bash
~/nixos/bin/nix-build-sccached llm-wiki some-other-package and-another-package -- --no-link
```

To run it from another directory, pass the nixpkgs checkout explicitly:

```bash
~/nixos/bin/nix-build-sccached \
  --nixpkgs-path ~/gits/nixpkgs \
  llm-wiki \
  -- --no-link --print-build-logs
```

You can override the cache directory if needed:

```bash
~/nixos/bin/nix-build-sccached \
  --nixpkgs-path ~/gits/nixpkgs \
  --sccache-dir /var/cache/ccache/sccache \
  llm-wiki \
  -- --no-link
```

Use `--dry-run` to inspect the generated Nix expression without starting a
build:

```bash
~/nixos/bin/nix-build-sccached --nixpkgs-path ~/gits/nixpkgs llm-wiki --dry-run
```

## Build Flake Packages With sccache

`--flake` builds `packages.<system>.<attr>` of a flake instead of nixpkgs
attributes. sccache comes from the flake's own `nixpkgs` input, so the cache
entries match the rustc that flake builds with:

```bash
~/nixos/bin/nix-build-sccached --flake ~/gits/bald bald-unwrapped -- --print-build-logs
```

A local path is resolved to an absolute path; inside a Git checkout Nix reads it
as `git+file` (tracked files only, uncommitted changes included). Any other
flake reference (`github:owner/repo/branch`) is passed to `builtins.getFlake`
unchanged. `--flake` and `--nixpkgs-path` are mutually exclusive.

## Check sccache Disk Usage

The most reliable way to check whether Nix builds are populating sccache is to
inspect the on-disk cache:

```bash
sudo du -sh /var/cache/ccache/sccache /var/cache/ccache 2>&1
```

To inspect the directory fanout and ownership:

```bash
sudo find /var/cache/ccache/sccache -maxdepth 2 -type d \
  -printf '%M %u %g %s %TY-%Tm-%Td %TH:%TM %p\n' | head -100
```

Entries owned by `nixbld*` users indicate that Nix sandbox builds are writing to
the cache.

## sccache Statistics Caveat

This command is still useful:

```bash
sudo env SCCACHE_DIR=/var/cache/ccache/sccache \
  /etc/profiles/per-user/felix/bin/sccache --show-stats
```

However, it may show zero compile requests even when the disk cache is being
populated. `sccache --show-stats` reports statistics from the sccache server it
can reach for the current user/session. Nix builds run under `nixbld*` sandbox
users, so a root or normal-user `sccache --show-stats` invocation can talk to a
different server context than the one used by the build.

When the stats output and disk contents disagree, trust the disk contents for
the question "is the Nix build writing cache entries?"

## ccache Statistics

The existing NixOS `programs.ccache` module provides a setgid wrapper for
checking ccache:

```bash
/run/wrappers/bin/nix-ccache --show-stats
```

This reports ccache, not sccache. For Rust packages wrapped by
`my.rustSccache`, expect the sccache directory to grow rather than the ccache
statistics.
