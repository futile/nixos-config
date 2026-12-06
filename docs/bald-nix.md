# bald on Nix: plan and design

Status (2026-12-06): done, everything is upstream. The maintainer reworked both PRs and
merged his versions, crediting me as co-author:

- kevinheavey/bald#9 replaced #4 (`BALD_LLVM_PLUGIN`): no `OnloadFailed::may_decline`, and
  the plugin's release is read from its versioned libLLVM dependency.
- kevinheavey/bald#10 replaced #5: the same flake, with the docs moved to `nix/README.md`,
  a release link with symbol order on x86_64-linux, and a node-run Wasm check. I built it in
  the sandbox before the merge (`nix flake check` passed).
- kevinheavey/bald#13 closed #3 (relink cache): the default cache moved above cargo's `out/`,
  and the retained output copy is made before rustc is released.

pale-darks `9c2d01e2d` follows `github:kevinheavey/bald` and dropped `BALD_CACHE=0` (bead
pdo-ipoq closed). Client relinks are now ~10 ms patch-links; the cargo round trip is on par
with wild (bald 2.5-2.9 s, wild 2.7-3.4 s). pdo-sn5y (LTO profile) is still open. The fork's
branches and the D3 worktree are deleted. The sections below are historical: they still
name the fork, `BALD_CACHE=0` and phases as they were planned.

Earlier status (2026-12-04, evening): phases 1-5 done. futile/bald branches `llvm-plugin-env` (ed7992a17,
D3 + c71b48aa0) and `nix-flake` (4694e44b3, rebased on upstream f1d934094) are pushed and
reviewed by Opus and Fable, with fixes applied. pale-darks links dev builds with bald
(0c33e70ad, lock bumped in 94e2180e8, `BALD_CACHE=0`; beads pdo-ipoq, pdo-sn5y). Upstream:
issue kevinheavey/bald#3 (relink cache), PR kevinheavey/bald#4 (`BALD_LLVM_PLUGIN`) and
draft PR kevinheavey/bald#5 (flake + README "Nix" install entry and "Using Bald with
Nix" section; depends on #4, rebase onto main once #4 merges).
The plan below (originally reviewed by a Claude Fable 5.2
subagent) is kept for reference. Covers three repos:

- `~/gits/bald`: fork [futile/bald](https://github.com/futile/bald) of
  [kevinheavey/bald](https://github.com/kevinheavey/bald); remote `fork`, upstream stays `origin`.
- `~/gits/pale-darks-online`: the consumer; incremental dev links now, linker-plugin LTO later (D4).
- `~/nixos`: sandbox compiler caching for the bald build, optional profile install.

## Goals

1. A Nix package of bald with LTO support, usable as a linker from pale-darks' devShell and
   installable into a profile.
2. Linker-plugin LTO supported and tested by the bald package itself: ELF through the LLVM gold
   plugin (D3), Mach-O/PE/Wasm through bald's LLVM helper. Using it from pale-darks
   (`-Clinker-plugin-lto`, LLVM sync with the nightly) comes later (D4).
3. bald as pale-darks' dev-profile linker (replacing wild) for incremental relinks.
4. A `flake.nix` contributed upstream to bald first; a nixpkgs package (`bald-unwrapped`, wrapped
   `bald`, `useBaldLinker`) possibly later, reusing the same `package.nix`.
5. A devShell for bald, mainly as a stepping stone for agents iterating on the package.
6. Compile bald's ~1.2k crates as rarely as possible.

Non-goals for now: building or testing on Darwin (`aarch64-darwin` is exposed but only
evaluated, D5), CI changes in the fork, GCC `-flto` through bald, the full bald test suite under Nix (it assumes Ubuntu: apt cross
compilers, qemu, wine32, i386 multilib, `/usr/lib/llvm-22`, binutils 2.44), bald for pale-darks'
Windows (cargo-xwin) and Wasm (SpacetimeDB module) links, a nixpkgs PR, a binary cache.

## Verified facts this design rests on

Checked 2026-12-04 against bald `b11f56510` (tag `v1.0.1` is the latest release), pale-darks
`nightly-2026-11-07`, the system `nixpkgs` registry pin, and Nix 2.35.6.

bald build:

- Workspace of 1275 crates, `Cargo.lock` without git sources, about 73 MB of tracked files
  (71 MB in `crates/`). `rust-version = "1.97"`; `rust-toolchain.toml` pins `1.100.0` with
  `llvm-tools`. nixpkgs `rustc` is 1.99.1.
- Release profile: `lto = "thin"`, `codegen-units = 1`, `debug = "line-tables-only"`. PGO is
  switched off upstream (`pgo/README.md`), so a plain release build matches the shipped binaries.
- `.cargo/config.toml` sets `linker = "scripts/link-ordered.sh"` for x86-64 Linux: `/bin/sh`,
  execs `cc`, uses `nm` for the optional symbol order. It also sets two test-only `[env]` values.
- Binaries: `bald` (all formats), `bald-elf`, `bald-macho`, `bald-pe`, `bald-wasm` plus
  `bald-wasm-lto`, and `bald-lto-build` (each its own package under `crates/`).
- The `lto` feature (default on) means different things per binary:
  - `bald-elf`: LLVM/GCC linker plugins only, no LLVM SDK at build time (CI checks this).
  - `bald`, `bald-pe`, `bald-wasm`, `bald-macho`: embed an LLVM LTO helper built by
    `crates/bald-lto-built/build.rs`. It finds `llvm-config` via `LLVM_CONFIG` (else PATH and
    Homebrew), needs a shared LLVM, `llvm/LTO/LTO.h` and `libLTO.so`, and compiles with `CXX`,
    falling back to `clang++` in `llvm-config --bindir` (absent in nixpkgs, where clang is a
    separate package). The absolute `libLTO.so` path is baked into the binary, so under Nix
    that LLVM becomes a runtime dependency of the package. nixpkgs' `llvm-config` fits
    (checked on LLVM 21): `--libdir` is the `lib` output holding `libLTO.so`, `--shared-mode`
    is `shared`; `verify::check` ignores the bindir off Windows.
  - The embedded helper is extracted into a private cache directory at link time. The runtime
    first looks for `libbald-lto-<major>.so` beside the running binary
    (`crates/bald-llvm-lto-adapter/src/adapter.rs:172-180`, `current_exe` resolves symlinks),
    which works without a writable cache; Nix sandboxes have no usable `HOME`.
    `bald-lto-build` ignores `LLVM_CONFIG`/`CXX` and needs `--llvm-config`/`--cxx`
    (`crates/bald-lto-build-lib/src/options.rs:25-33`, `build.rs:62-64`).
- `rustPlatform`'s `cargoBuildHook` sets `CARGO_TARGET_<triple>_LINKER` (and `CC_<triple>`)
  from the global stdenv, which beats `.cargo/config.toml`: `scripts/link-ordered.sh` never runs
  in a Nix build (`pkgs/build-support/rust/lib/default.nix`, `hooks/cargo-build-hook.sh`).
- Dev tooling: `uv.toml` requires uv `==0.12.8` (nixpkgs has 0.13.5, which uv rejects) and only
  managed Pythons; script shebangs use `uv run --managed-python --python 3.13` (works on NixOS
  through nix-ld). bald's `AGENTS.md` requires six `scripts/check-*.py` before committing.

bald at link time (ELF):

- `-flto` inputs go through the compiler's plugin (`LLVMgold.so`, GCC's `liblto_plugin.so`).
  Without a usable `-plugin`, `crates/bald-gcc-lto-discovery` asks `clang`/`cc`
  `-print-file-name=LLVMgold.so`, then `/usr/lib/llvm-*`. For bitcode newer than the found
  plugin it searches `clang-<major>` on PATH and FHS/Homebrew prefixes (`bald-llvm-locate`),
  which finds nothing on NixOS.
- Every ELF invocation not named `ld.bfd`/`*-ld.bfd` runs in LLD mode
  (`crates/bald-args/src/lib.rs:99-102`), including `ld.bald` and `bald-elf`, and LLD mode drops `-plugin` whoever passes it
  (`crates/bald-args-state/src/lib.rs`, `set_plugin`); "`-plugin` always wins" holds only in
  GNU mode. nixpkgs' clang wrapper answers `-print-file-name=LLVMgold.so` with the bare name
  (also with `-L`/`LIBRARY_PATH`; checked on 21.1.8), and the fallback search needs a real
  `<root>/bin/clang[-N]` next to `<root>/lib/LLVMgold.so`. **So without a change, ELF
  linker-plugin LTO through bald cannot find a plugin on Nix** (D3).
- Bitcode is readable only by the same or a newer LLVM. pale-darks' nightly is rustc
  1.101.0-nightly with LLVM 23.1.5; nixpkgs has `llvmPackages_23` at 23.1.3 (same major).
  pale-darks' `clang` is currently the nixpkgs default, LLVM 21.1.8. nixpkgs' `llvm.lib`
  ships `LLVMgold.so`, and nixpkgs patches clang to pass that path
  (`clang-at-least-16-LLVMgold-path.patch`).
- The plugin is `dlopen`ed into the bald process, so its glibc and libstdc++ (which binds to
  bald's already loaded `libgcc_s`) must be compatible with the ones bald was built against.
  Taking the plugin from bald's own `llvmPackages` avoids the question.
- Incremental layout is the default for links whose objects carry debug info, unless the link
  gets `-O1`+, LTO, `-s`, ICF, `-r`, `-T` or section addresses (`compatibility.md`, "Incremental
  layout"). rustc passes `-Wl,-O1` only for `opt-level` 2 and 3; opt-level 0 and 1 pass nothing,
  and cranelift objects carry `.debug_info`/`.debug_line` (tested with pale-darks' nightly,
  `-Zcodegen-backend=cranelift -Copt-level=1 -g -Csplit-debuginfo=unpacked`). pale-darks' dev
  links (bin crate at opt-level 1) are therefore incremental; release/dist links are not.

Nix linker integration:

- nixpkgs `cc-wrapper` already passes `-Wl,-dynamic-linker=…` and the libc `-L` flags; only
  `ld-wrapper.sh` adds RUNPATH entries for libraries from the store. Unwrapped linkers produce
  binaries that lack RUNPATHs for non-libc store libraries.
- nixpkgs wraps alternative linkers with `wrapBintoolsWith` + `ld-wrapper.sh` (`mold`, `wild` in
  `pkgs/top-level/all-packages.nix`) and offers stdenv adapters (`useMoldLinker`,
  `useWildLinker` in `pkgs/stdenv/adapters.nix`). `wild-unwrapped` is the packaging template.
- `ld-wrapper.sh` adds ELF-only flags (`-dynamic-linker`, `-rpath`), so only ELF entry points
  may be wrapped.
- bald picks its flavor from `argv[0]` (`crates/bald-args-spelling/src/program.rs`); names it
  does not know (such as `bald-elf`, or the real binary behind a wrapper script) keep target
  auto-detection / the binary's own format.

## Design

### bald fork: branch `nix-flake`

Files (all intended for the upstream PR):

```text
flake.nix            outputs, filtered src, devShell, checks
flake.lock
nix/package.nix      bald-unwrapped, nixpkgs style (callPackage, takes src)
nix/wrapper.nix      wrapped bald: ld-wrapper around the ELF entry points
README.md            short "Nix" install/usage section
```

Plus, per D3, a small source change (an env override for the LLVM gold plugin, read
through `bald-env` so `scripts/check-env-reads.py` passes), in its own commit so it can go
upstream separately from the flake.

Inputs: `nixpkgs` (nixpkgs-unstable), `rust-overlay` (devShell only). No flake-utils; a small
`forAllSystems` over `x86_64-linux`, `aarch64-linux` and `aarch64-darwin` (D5: Darwin outputs
are evaluated, never built here; `nix flake check --all-systems` on Linux evaluates them).

`nix/package.nix`, roughly:

```nix
{ lib, stdenv, rustPlatform, makeWrapper, llvmPackages, src, version, cargoLock ? null, withLto ? true }:
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "bald-unwrapped";
  inherit version src cargoLock;
  cargoBuildFlags = [ "-p" "bald" "-p" "bald-elf" "-p" "bald-macho" "-p" "bald-pe" "-p" "bald-wasm" "-p" "bald-lto-build" ];
  buildNoDefaultFeatures = !withLto;
  nativeBuildInputs = [ makeWrapper ];
  env = lib.optionalAttrs withLto {
    LLVM_CONFIG = "${lib.getDev llvmPackages.llvm}/bin/llvm-config";
    CXX = "${llvmPackages.clang}/bin/clang++";
  };
  doCheck = false; # suite needs the Ubuntu toolchain set; see flake checks
  postInstall = lib.optionalString withLto ''
    # prebuilt helper beside the linkers (libbald-lto-23.so / .dylib): LTO without a writable cache
    $out/bin/bald-lto-build --llvm-config "$LLVM_CONFIG" --cxx "$CXX" --install-dir $out/bin
  '' + lib.optionalString (withLto && stdenv.hostPlatform.isLinux) ''
    # D3: ELF gold plugin from this package's own LLVM (Mach-O LTO uses the helper instead)
    wrapProgram $out/bin/bald-elf --set-default BALD_LLVM_PLUGIN \
      ${lib.getLib llvmPackages.llvm}/lib/LLVMgold.so   # same for bald; name TBD
  '';
  passthru = {
    inherit llvmPackages;
    llvmMajor = lib.versions.major llvmPackages.llvm.version;
  };
  meta = { license = lib.licenses.mit; mainProgram = "bald"; platforms = lib.platforms.linux ++ lib.platforms.darwin; };
})
```

- Default `llvmPackages = llvmPackages_23`: matches stable rustc 1.100's LLVM 23 and pale-darks'
  nightly. It is the LLVM of the embedded/prebuilt helper (Wasm, PE, Mach-O) and, per D3,
  of the ELF gold plugin, so `passthru.llvmMajor` is what consumers compare.
- Default stdenv, no `clangStdenv`/`llvmPackages.stdenv` override: `cargoBuildHook` takes the
  linker from the global stdenv anyway, so the override would only supply `CXX`. Setting `CXX`
  explicitly is simpler and the same in package and devShell.
- `wrapProgram` turns `bald-elf` into a shell script, adding a fork/exec per link on top of
  `ld-wrapper`; measure (phase 3). Alternative: bake the default in at build time.
- The flake passes `cargoLock.lockFile = ./Cargo.lock` (no hash to maintain); nixpkgs would use
  `cargoHash` instead.
- `src` is a `lib.fileset.toSource` of `Cargo.toml`, `Cargo.lock`, `crates`, `third-party`,
  `LICENSE` (`.cargo/config.toml` and `scripts/link-ordered.sh` are unused in Nix builds, see
  above; workspace members are `crates/*`, `Cargo.lock` has 70 registry and no git sources).
  Edits to `flake.nix`, docs, scripts or CI then don't change the derivation. The size gain is negligible; Nix 2.35 still
  copies the tracked tree on flake evaluation (no lazy trees assumed). A missing file fails the
  build loudly.

`nix/wrapper.nix` (modelled on nixpkgs `wild`):

- `wrapBintoolsWith { bintools = bald-unwrapped; extraBuildCommands = … }` with
  `wrap ld.bald ${ldWrapper} ${bald-unwrapped}/bin/bald-elf` (and the target-prefixed name);
  on Darwin `bald-macho` instead of `bald-elf` (D5, unverified: whether bald accepts all
  flags Darwin's `ld-wrapper` and clang driver add).
  `ldWrapper` is `${path}/pkgs/build-support/bintools-wrapper/ld-wrapper.sh` from the consuming
  nixpkgs.
- Do not wrap `ld` itself (unlike `wild`): a devShell would otherwise shadow binutils' `ld`.
- Symlink the remaining binaries (`bald`, `bald-pe`, `bald-wasm`, …) unwrapped.
- Takes `bald-unwrapped` as an argument, so a consumer can wrap a prebuilt unwrapped package
  with its own nixpkgs.

Flake outputs:

| Output | Content |
|---|---|
| `packages.<system>.bald-unwrapped` | `nix/package.nix` |
| `packages.<system>.bald`, `.default` | `nix/wrapper.nix` around it |
| `overlays.default` | `bald-unwrapped` and `bald` built from the consumer's nixpkgs |
| `devShells.<system>.default` | see below |
| `checks.<system>.*` | smoke tests below |
| `formatter` | `nixfmt-tree` |

devShell:

- Plain `mkShell` with the same `LLVM_CONFIG` and `CXX` as the package (one shared `let`
  binding). Not `inputsFrom = [ bald-unwrapped ]`: that would put
  nixpkgs' rustc/cargo on PATH next to the pinned toolchain.
- Rust from rust-overlay's `fromRustupToolchainFile ./rust-toolchain.toml` (exactly 1.100.0
  with `llvm-tools`, as upstream's scripts expect). Locally, rustup would also work, but an
  upstream flake should not depend on it.
- uv 0.12.8 as a small fetched static (musl) binary, `nodejs` for `npm/` and
  `scripts/check-duplicates.py`.
- No caching configuration: kache arrives through the user's `RUSTC_WRAPPER`.
- `.envrc` with `use flake` stays untracked (`.git/info/exclude`, also `/.direnv/`).

Checks (run in the sandbox, `HOME` unusable, so they also cover the prebuilt helper). Checks 2
and 3 are the package's proof of LTO support (D4). Linux runs 1-4; Darwin gets 1-3 with Mach-O
in place of ELF and the helper in place of the gold plugin, evaluated only (D5):

1. C hello world with `clang --ld-path=ld.bald` (wrapped), run it, and check its RUNPATH and
   interpreter point into the store.
2. C with `-flto=thin`, linked through `ld.bald`, with `--verbose` naming the package's own
   LLVM 23 `LLVMgold.so` (fails today, see D3).
3. Wasm: an object from `llvmPackages.clang-unwrapped --target=wasm32 -flto -c` (the wrapped clang
   adds hardening flags wasm32 rejects), linked by `bald-wasm --no-entry` (helper path).
4. Optional: `scripts/test-installed-linkers.sh $out/bin --lto`, if gcc `-B`, mingw `as` and the
   sandbox cooperate; otherwise skip.

### pale-darks integration

Input:

```nix
bald.url = "github:futile/bald/nix-flake"; # upstream once merged; no nixpkgs follows (D1)
```

bald keeps its own `flake.lock`, so it only rebuilds when the `bald` input is bumped, not on
every pale-darks nixpkgs bump. Per D3, the gold plugin comes from bald's own
`llvmPackages`, so nothing from pale-darks' nixpkgs pin is loaded into the bald process and the
two pins never meet at runtime.

devShell changes:

- Add bald: the input's prebuilt `packages.<system>.bald-unwrapped` (bald's nixpkgs), wrapped
  with pale-darks' own nixpkgs via the input's `nix/wrapper.nix`, so `ld-wrapper` matches the
  glibc that pale-darks' cc-wrapper links against. Not the overlay: that would rebuild bald with
  pale-darks' nixpkgs. Keep `wild` and `mold` for now.
- pale-darks uses `flake-utils.eachDefaultSystem` (its `.cargo/config.toml` also has a Darwin
  target): guard the bald parts by availability, `lib.optionals (bald.packages ? ${system})`,
  not `isLinux`, so `aarch64-darwin` picks bald up too (D5). This does not make the pale-darks
  shell work on macOS (wild, mold, spacetimedb, tiled are untested there); `[profile.dev]
  rustflags` apply to every target, and `ld.bald` at least exists on both.
- clang, lld and llvm stay at nixpkgs' default (21): dev links are not LTO links, and per D3
  the clang driver plays no part in the plugin choice anyway.
- A guarded sccache override for the bald build (D2, see `~/nixos` below).
- `.envrc` runs `use_flake`, so the first shell entry after adding the input, and the first after
  every bald bump, block on a full bald build (cached by sccache, D2).

Cargo profiles:

- `[profile.dev] rustflags`: `--ld-path=ld.wild` becomes `--ld-path=ld.bald`. Measure dev relink
  times against wild, and also against the unwrapped `bald-elf`: pale-darks' own flake comment
  puts `ld-wrapper` at about 0.3 s per link, and the shell already sets `LD_LIBRARY_PATH` and gets
  the dynamic linker from cc-wrapper.
Later (D4), not part of the first pale-darks integration:

- Drift check: rustup's nightly is not visible at eval time, so a `shellHook` (in the spirit of
  `warnDistPin`) warns when the LLVM major from `rustc -vV` differs from
  `bald-unwrapped.passthru.llvmMajor`. Bumping the nightly to LLVM 24 then means rebuilding bald
  against LLVM 24 (a bald input whose default moved, or `bald-unwrapped.override` with
  `llvmPackages_24` from bald's own nixpkgs, `bald.inputs.nixpkgs`). Only LTO links care.
- Moving clang, lld and llvm to `llvmPackages_23` together, only for cross-language LTO (C
  dependencies compiled by clang 23 with `-flto`).
- A new local-only profile for linker-plugin LTO (name TBD, e.g. `release-lto`), inheriting
  `dist`, with `lto = false` and rustflags `-Clinker-plugin-lto -Clink-arg=--ld-path=ld.bald`
  (`-Clink-arg=-flto` only makes clang add a `-plugin` that LLD mode drops; rustc passes the
  `-plugin-opt`s itself; rustc only rejects `embed-bitcode=no` together with `-C lto`). `dist`
  itself stays untouched: release CI runs cargo-dist on Ubuntu with mold and has no bald.
- What this profile buys: the prebuilt std and gcc-built C dependencies stay outside
  linker-plugin LTO, so it optimizes no more than `dist`'s `lto = "thin"`, where rustc's own LTO
  includes std. Its value is exercising bald's LTO path (and, later, cross-language LTO and
  bald's incremental ThinLTO cache); compare output size and speed with `dist` before relying
  on it.
- kache caches linked executables by default (`cache.cache_executables`). Check that bald notices
  when kache restored an older binary next to its relink state; if not, disable that kache option
  for pale-darks. (Relink state across bald upgrades is safe: bald keys it on its own build ID,
  `crates/bald-relink-args/src/lib.rs:73-76`.)

### `~/nixos`

- No system-wide bald by default. pale-darks pins and builds it; if a profile install is wanted,
  expose `packages.bald` from pale-darks' flake and `nix profile add ~/gits/pale-darks-online#bald`
  (same store path, no second build). A `~/nixos` flake input would mean another build per nixpkgs
  pin.
- Sandbox caching uses the existing sccache setup (`my.rustSccache`, `/var/cache/ccache/sccache`,
  already used by several `nixbld` users; see [nix-sccache.md](nix-sccache.md)):
  - Extend `bin/nix-build-sccached` (or add a sibling) to take a flake installable, e.g.
    `nix-build-sccached --flake ~/gits/bald#bald-unwrapped`, applying `RUSTC_WRAPPER` and
    `SCCACHE_DIR` through `overrideAttrs` with `--impure --expr`. Agents use this when iterating
    on the package.
  - pale-darks applies the same environment to `bald-unwrapped` through a guarded
    `overrideAttrs` (D2). The writability check comes first in `preBuild`, before the
    `mkdir -p "$SCCACHE_DIR"` that `modules/sccache.nix` does: when the directory is not
    writable in the sandbox, it unsets `RUSTC_WRAPPER`, so the build still works on any machine.
  - Both take `sccache` from bald's nixpkgs (`bald.inputs.nixpkgs`). Since bald keeps its own
    lock (D1), iteration builds in the bald repo and pale-darks' build use the same rustc and
    share cache entries. The two derivations differ (different override code), so pale-darks
    still runs one build per bump, but mostly from cache. Identical derivations would need one
    shared override definition; not a goal.
- kache stays the interactive wrapper (devShell/cargo). Using it in sandbox builds is deferred:
  see "kache in Nix sandboxes" below.

## Phases

Each phase ends with its checks passing and a commit in the repo it touches.

1. **Caching helper** (`~/nixos`). Flake support in `nix-build-sccached`, docs in
   `nix-sccache.md`. First, so package iteration is cached.
2. **Package** (bald fork, `nix-flake` branch). `nix/package.nix`, filtered `src`, flake
   `packages.bald-unwrapped`, the D3 change. Done: `bald --version`, `bald-wasm-lto` and
   `libbald-lto-23.so` in `$out/bin`, no "this bald embeds no LLVM LTO helper" message, closure
   contains LLVM 23 `lib`; `aarch64-darwin` evaluates.
3. **Wrapper and checks.** `nix/wrapper.nix`, `packages.bald`, `overlays.default`, checks 1-3
   (4 optional). Done: `nix flake check` passes and `nix flake check --all-systems` evaluates
   the Darwin outputs.
4. **pale-darks.** Input, wrapped bald, availability guard, guarded sccache override,
   dev-profile switch (no LTO profile or drift check yet, D4). Verify:
   - Dev relinks are incremental (bald `--stats`) and faster than wild; measure wrapped and
     unwrapped.
   - The kache executable-cache interaction above.
5. **devShell.** rust-overlay toolchain, uv 0.12.8, node, LLVM env; `cargo build -p bald` and the
   six `scripts/check-*.py` work in it.
6. **Upstream.** README "Nix" section, bald's commit checks, then ask before opening an issue
   or PR (external action); the D3 change may go as its own PR. Afterwards switch pale-darks'
   input to upstream.

Later: nixpkgs (`pkgs/by-name/ba/bald-unwrapped`, `bald` in `all-packages.nix`, `useBaldLinker`,
`passthru.tests`, `cargoHash`); pale-darks' LTO profile and drift check (D4); bald for
pale-darks' Wasm module and Windows cross builds (`bald-pe` as `lld-link` for cargo-xwin);
cross-language LTO; a binary cache; building/testing Darwin (e.g. a `macos-15` GitHub Actions
job on the fork, not before asked); GCC `-flto` through bald (LLD mode likely drops gcc's
`-plugin` too).

## Risks and things to verify

- **Plugin discovery** (D3): upstream may want a different interface for the source change
  (env var vs build-time default vs honoring `-plugin`).
- **Wrapper overhead:** `ld-wrapper` plus a `wrapProgram` script per link; measure (phase 4).
- **Build time:** release ThinLTO with `codegen-units = 1` over ~1.2k crates; only the crate
  compiles are cacheable, the final LTO link is not.
- **Closure size:** LTO support pulls LLVM 23 `lib` into the runtime closure (the price of LTO
  working out of the box). `withLto = false` gives a lean variant.
- **LLVM drift** (with the later LTO profile): nightly bumps can move to LLVM 24 before nixpkgs
  or this flake; the sync check only warns.
- **Darwin is untested** (D5): outputs only evaluate; the first real build on a Mac may fail
  (helper `.dylib` install names, Darwin `ld-wrapper` flags, `bald-macho` behind clang).
- **LTO benefit:** linker-plugin LTO may not beat `dist`'s rustc thin LTO for pale-darks (see
  Cargo profiles).
- **Upstream interest** in a flake (and in the D3 change) is unknown.

## bald's relink cache under cargo >= 1.100 (finding, 2026-12-04)

- Cargo >= 1.100 always uses the new build-dir layout. Before each rustc run of a unit, it
  calls `remove_dir_all` on the unit's `build/<pkg>/<hash>/out/` (cargo `111443f3d`,
  `src/compiler/mod.rs:410-416`, "to avoid overwriting a file that is hardlinked outside of
  build-dir"). The only opt-out is `__CARGO_TEMPORARY_BUILD_DIR_NEW_LAYOUT_OPT_OUT=1`.
- bald's default cache is `<output>.bald-cache*` beside the output, so cargo deletes it before
  every link. In pale-darks every dev link was full (`--stats`: `CacheUnavailable`).
- `--cache=/elsewhere` keeps the cache, but the relink still declines (`OutputChanged`).
  bald's kept output copy (`<cache>.output`, made in the forked teardown and used to restore
  the output rustc/cargo deleted) never appeared, so restoring fails. Not root-caused. One
  suspect is cargo's uplift hard link changing the output's ctime during the copy. ZFS 2.4.4
  block cloning is active.
- The cache upkeep cost more than it saved. Cargo totals for a client relink (6 runs): wild
  4.1-4.7 s, ld.bald with cache 7.5-15 s, ld.bald with `BALD_CACHE=0` 3.2-4.4 s. strace showed
  cargo's uplift `linkat` blocking 13 s behind bald's teardown.
- Minimal repro (`/tmp/bald-cargo-repro/repro.sh`: cargo 1.100.0, a bin using regex, a
  `no_mangle` static added per build, no RUSTC_WRAPPER): relinks are flaky in both layouts.
  Accepted relinks: 3/12 with the new layout, 4/12 with the opt-out. Declines are
  `OutputChanged`, and rustc deletes the output before every link. So the cargo wipe is not
  the only cause. Posted as https://github.com/kevinheavey/bald/issues/3 after user review (draft `/tmp/bald-cargo-repro/ISSUE.md`;
  upstream has no CONTRIBUTING or LLM policy, and the draft discloses AI help).
- User decision: switch pale-darks' dev linker to bald anyway (with `BALD_CACHE = "0"`).
- pale-darks sets `BALD_CACHE = "0"` in its devShell for now. Upstream issue candidate (ask
  first): keep the cache, and the kept output, outside cargo's wiped `out/`, e.g. per-output
  entries under a cache directory.
- Later corrections (issue #3 comments): the `out/` wipe comes from rust-lang/cargo#17675 and is
  only in recent nightlies (pale-darks' `nightly-2026-11-07`), not in stable 1.100.0. The
  `OutputChanged` declines came from outputs without a build ID: cargo's uplift hard link moved
  the output's ctime while bald was still copying it.
- Resolved (2026-12-06) by kevinheavey/bald#13. The cache now sits in
  `build/<pkg>/<hash>/<bin>.bald-cache.d/`. The output is cloned, or copied under a read
  lease, before rustc is released. pale-darks dropped `BALD_CACHE=0` (`9c2d01e2d`).

## kache in Nix sandboxes (findings, deferred)

From kache's docs and source (`kunobi-ninja/kache` `4c17e21`, 2026-12-04):

- Without a reachable daemon the wrapper compiles and caches locally; the engine may also try to
  start a daemon inside the build. Configure via `KACHE_CACHE_DIR`, `KACHE_RUNTIME_DIR` (set it
  to `$TMPDIR`), and `KACHE_CONFIG` (the sandbox cannot see `/etc/kache/config.toml`); keep
  `build_script_hermetic` off.
- Sandbox paths are stable (`/build/source`, `/build/cargo-vendor-dir`), which suits its keys
  (`CARGO_MANIFEST_DIR` is never normalized).
- Several writing users are not supported as is:
  - `index.db` is created by bundled SQLite as `0644` regardless of umask, and `-wal`/`-shm`
    copy its mode, so other build users cannot write the index.
  - Lock files (`<key>.lock`, `gc.lock`) and directories follow the builder's umask (`0022`), so
    other users can neither open the locks read-write nor add entries. Locks are `flock`-based.
  - Blobs are sealed `0444`/`0555` for shared readers; there is no ownership check, and the docs
    describe shared readers (`readonly_store`) but not shared writers.
- Possible workaround, untested: cache dir `2770 root:nixbld`, `umask 002` in `preBuild`,
  `index.db` pre-created as an empty `0660` file. Explicit `0644` writes elsewhere and GC could
  still fail. Test it on a small crate with two consecutive builds (different `nixbld` users)
  before relying on it; then it could replace sccache in the helpers above.

## Decisions

Made:

- Committed-layout flake on a fork branch, not parasite-nix: package-first, and the store copy on
  evaluation is acceptable (nix-direnv only re-evaluates on `flake.nix`/`flake.lock` changes).
- Upstream flake before nixpkgs; `nix/package.nix` written so nixpkgs can reuse it.
- Default `llvmPackages_23`; wrap only ELF names, not `ld`.
- Filtered `src` via `lib.fileset`.
- Sandbox caching via the existing sccache setup; kache only interactively for now.
- Linker-plugin LTO (later) in a new local-only profile; CI `dist` untouched.
- **D1** (user, 2026-12-04): pale-darks' `bald` input keeps bald's own `flake.lock` (no
  `follows`): rarer rebuilds; linker-plugin LTO only matters for release-type builds, not the
  cranelift dev loop. Per D3 the pins don't meet at runtime; the later `shellHook` LLVM check
  covers drift against the nightly.
- **D2** (user, 2026-12-04): guarded sandbox-sccache override for the bald build in pale-darks'
  flake.
- Default stdenv plus explicit `CXX`, no clang stdenv (review finding: `cargoBuildHook` ignores
  the override for linking).
- **D3** (user, 2026-12-04): bald finds `LLVMgold.so` on Nix through a small source change in
  the fork: an env override (e.g. `BALD_LLVM_PLUGIN`, alongside the existing
  `BALD_LTO_ADAPTER`; read through `bald-env`), set by the package to its own LLVM's plugin. The
  fork carries the patch until upstream takes it. Rejected: a shim directory with a fake
  `bin/clang-23` (depends on internals of the search, fragile) and GNU mode via `ld.bfd` (GNU ld
  semantics for LTO links, more wrapper plumbing).
- **D4** (user, 2026-12-04): the bald package supports and tests linker-plugin LTO itself;
  pale-darks gets only the dev linker for now, its LTO profile and LLVM drift check come later
  if wanted.
- **D5** (user, 2026-12-04): expose `aarch64-darwin` (no `x86_64-darwin`), evaluated only;
  no CI changes in the fork for now. pale-darks guards bald by availability, not `isLinux`.
