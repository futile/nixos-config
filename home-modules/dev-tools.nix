# Rust/JS development tooling with compiler caches. Builds run in background-build.slice
# (custom-packages/cargo-build-slice.nix); size and pin that slice per host if needed,
# see hosts/nixos-work/home.nix. Needs modules/workstation.nix for /etc/kache/config.toml.
{
  config,
  osConfig,
  pkgs,
  ...
}:
let
  # Ships paired `kache` and `kache-engine`; take both from this one package.
  kache = pkgs.nixpkgs-unstable.kache;
  # kache hands uncached invocations to sccache ([cache] fallback in modules/workstation.nix).
  # To revert, set this back to "sccache".
  # Profile path, not the store path: session variables reach running sessions only at the
  # next login, so a store path would pin every new shell to the previous kache release.
  rustcWrapper = "${config.home.profileDirectory}/bin/kache";
in
{
  home.packages = with pkgs; [
    kache

    # 2026-06-25 I give in. _Everything_ seems to need this...
    nodejs
    # yarn/pnpm shims that use the version a project's `packageManager` pins; wins over nodejs's bundled corepack
    (lib.hiPrio corepack)

    # rust tools; rustup's cargo wrapped to build in background-build.slice
    (callPackage ../custom-packages/cargo-build-slice.nix { })
    cargo-edit
    cargo-nextest
    cargo-binstall
    cargo-cache
    cargo-watch
    cargo-dist
    cargo-release
    sccache
  ];

  home.sessionVariables = {
    # can also put this into ~/.cargo/config.toml, but I don't have this on all systems atm.
    # ref: https://github.com/mozilla/sccache?tab=readme-ov-file#usage
    RUSTC_WRAPPER = rustcWrapper;
    SCCACHE_CACHE_SIZE = "50G";
  };

  systemd.user.services.sccache = {
    Unit.Description = "sccache compiler cache";

    Service = {
      Type = "simple";
      Slice = "background-build.slice";
      ExecStart = "${pkgs.sccache}/bin/sccache";
      Environment = [
        "SCCACHE_START_SERVER=1"
        "SCCACHE_NO_DAEMON=1"
        "SCCACHE_IDLE_TIMEOUT=0"
        "SCCACHE_DIR=${config.xdg.cacheHome}/sccache"
        "SCCACHE_CACHE_SIZE=${config.home.sessionVariables.SCCACHE_CACHE_SIZE}"
        # For hung compile requests (jobserver token leak, mozilla/sccache#2874, #2887), add
        # SCCACHE_LOG=sccache=debug and SCCACHE_LOG_MILLIS=1; stderr goes to journald. Off by
        # default: it was about a quarter of all journal lines.
      ];
      Restart = "on-failure";
      RestartSec = "5s";
    };

    Install.WantedBy = [ "default.target" ];
  };

  # Started by the session, not by the first build (which would put the daemon in cargo's scope).
  # The compilers it runs are spawned by the kache client and stay in cargo's scope.
  systemd.user.services.kache = {
    Unit = {
      Description = "kache compiler cache daemon";
      # On a config change the daemon exits cleanly within 15s, and the next build then starts one
      # in cargo's scope; restart it during the switch instead. Remove once kache starts this unit
      # itself (kunobi-ninja/kache#2322), as it only recognizes units without unknown keys.
      X-Restart-Triggers = [ "${osConfig.environment.etc."kache/config.toml".source}" ];
    };

    Service = {
      Type = "simple";
      Slice = "background-build.slice";
      ExecStart = "${kache}/bin/kache daemon run";
      Environment = [ "KACHE_LOG=kache=info" ];
      Restart = "on-failure";
      RestartSec = "5s";
    };

    Install.WantedBy = [ "default.target" ];
  };

  # Writes back jobserver tokens leaked when sccache kills a compile mid-flight (nixos-32i).
  systemd.user.services.sccache-token-guard = {
    Unit = {
      Description = "Refill sccache jobserver tokens leaked by killed compiles";
      After = [ "sccache.service" ];
    };

    Service = {
      ExecStart = "${pkgs.python3}/bin/python3 -u ${../bin/sccache-token-guard} /sys/fs/cgroup/user.slice/user-%U.slice/user@%U.service/background.slice/background-build.slice/sccache.service";
      Restart = "on-failure";
      RestartSec = "5s";
    };

    Install.WantedBy = [ "default.target" ];
  };
}
