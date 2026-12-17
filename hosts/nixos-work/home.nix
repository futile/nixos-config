{
  config,
  pkgs,
  flake-inputs,
  thisFlakePath,
  system,
  ...
}:
let
  flakeRoot = flake-inputs.self.outPath;
  # KeePassXC sometimes opens a normal window even with --minimized on Niri.
  # Once the tray exists, closing that window follows KeePassXC's
  # MinimizeOnClose/MinimizeToTray settings and leaves it running in the tray.
  closeKeePassXCStartupWindow = pkgs.writeShellScript "close-keepassxc-startup-window" ''
    sleep 1

    window_id="$(
      ${pkgs.niri}/bin/niri msg -j windows \
        | ${pkgs.jq}/bin/jq -r 'map(select(.app_id == "org.keepassxc.KeePassXC")) | first | .id // empty'
    )"

    if [[ -n "$window_id" ]]; then
      ${pkgs.niri}/bin/niri msg action close-window --id "$window_id"
    fi
  '';

  # background-build.slice leaves physical core 0 (SMT pair 0,1) to interactive work
  # and gets every CPU while the session is idle (docs/background-build-cpuset.md).
  buildCpusRestricted = "2-15";
  setBuildCpus =
    cpus:
    "/run/current-system/sw/bin/systemctl --user set-property --runtime background-build.slice AllowedCPUs=${cpus}";
  restrictBuildCpus = setBuildCpus buildCpusRestricted;

  # Ships paired `kache` and `kache-engine`; take both from this one package.
  kache = pkgs.nixpkgs-unstable.kache;
  # kache hands uncached invocations to sccache ([cache] fallback in default.nix).
  # To revert, set this back to "sccache".
  # Profile path, not the store path: session variables reach running sessions only at the
  # next login, so a store path would pin every new shell to the previous kache release.
  rustcWrapper = "${config.home.profileDirectory}/bin/kache";
in
{
  imports =
    let
      home-modules = "${flakeRoot}/home-modules";
    in
    [
      "${home-modules}/base.nix"
      "${home-modules}/shell-common.nix"
      # "${home-modules}/helix.nix"
      "${home-modules}/git.nix"
      "${home-modules}/git-extra.nix"
      "${home-modules}/jj.nix"
      "${home-modules}/agents.nix"
      "${home-modules}/codex.nix"
      "${home-modules}/codex-token-optimization.nix"
      "${home-modules}/pi.nix"
      # "${home-modules}/serena.nix" # disabled 2026-12, see that file
      "${home-modules}/gascity.nix"
      "${home-modules}/nix-profile-snapshot.nix"
      "${home-modules}/fish.nix"
      "${home-modules}/nushell.nix"
      "${home-modules}/desktop-common.nix"
      "${home-modules}/blender-mcp.nix"
      "${home-modules}/desktop-gdrive.nix"
      "${home-modules}/signal-desktop.nix"
      "${home-modules}/halloy.nix"
      # "${home-modules}/vivaldi.nix"

      # "${home-modules}/hyprland.nix"

      "${home-modules}/gammastep.nix"
      "${home-modules}/niri.nix"

      # > VA-API is enabled by default for Intel GPUs [10] if you are using Firefox 115 or a later version. For other GPUs, set media.ffmpeg.vaapi.enabled to true in about:config.
      # from https://wiki.archlinux.org/title/Firefox#Hardware_video_acceleration
      "${home-modules}/firefox.nix"

      "${home-modules}/zoom.nix"
      "${home-modules}/kitty.nix"
      "${home-modules}/wezterm.nix"
      # "${home-modules}/doom-emacs.nix" # emacs drains cpu for no reason :(
      "${home-modules}/nvim-lazy.nix"
      # flake-inputs.hyprland.homeManagerModules.default

      "${home-modules}/zellij.nix"
      # "${home-modules}/sbt.nix"
      "${home-modules}/yazi.nix"
      "${home-modules}/mpv.nix"

      # for Zencoder.ai.. (:
      "${home-modules}/vscode.nix"
    ];

  my.codex.configToml = "${thisFlakePath}/dotfiles/codex/hosts/nixos-work/config.toml";
  my.pi = {
    enable = true;
    settingsJson = "${thisFlakePath}/dotfiles/pi/hosts/nixos-work/settings.json";
    mcpAdapterJson = "${thisFlakePath}/dotfiles/pi/hosts/nixos-work/mcp-adapter.json";
  };
  # my.serena = {
  #   configYml = "${thisFlakePath}/dotfiles/serena/hosts/nixos-work/serena_config.yml";
  #   globalMemoriesDir = "${thisFlakePath}/dotfiles/serena/hosts/nixos-work/memories/global";
  # };

  xdg = {
    enable = true;
    autostart.enable = true;
    configFile =
      let
        hyprland = "${config.home.homeDirectory}/nixos/dotfiles/hyprland";
        noctalia = "${config.home.homeDirectory}/nixos/dotfiles/noctalia/nixos-work";
      in
      {
        "hypr/local.conf".source = config.lib.file.mkOutOfStoreSymlink "${hyprland}/local.conf";

        # don't symlink this, it changes whenever light/dark mode changes etc.
        # "noctalia/colors.json".source = config.lib.file.mkOutOfStoreSymlink "${noctalia}/colors.json";

        "noctalia/config.toml".source = config.lib.file.mkOutOfStoreSymlink "${noctalia}/config.toml";
        "noctalia/notification-rules.json".source =
          config.lib.file.mkOutOfStoreSymlink "${noctalia}/notification-rules.json";
        "kitty/theme.conf".text = pkgs.lib.mkForce ''
          include themes/lume.conf
          globinclude themes/noctalia.conf
        '';

        # systemd-xdg-autostart-generator ignores KeePassXC's desktop-file
        # tray/delay hints. Delay the generated unit until the shell tray is up,
        # then close any initial window that KeePassXC still opens.
        "systemd/user/app-org.keepassxc.KeePassXC@autostart.service.d/delay-start.conf".text = ''
          [Service]
          ExecStartPre=${pkgs.coreutils}/bin/sleep 7
          ExecStart=
          ExecStart=${config.programs.keepassxc.package}/bin/keepassxc --minimized
          ExecStartPost=${closeKeePassXCStartupWindow}
        '';

        # Keep desktop apps and the compositor in RAM while builds compete for memory.
        # Only effective up to the user@.service protection set in default.nix.
        # MemoryLow is best effort (fast build allocations breached it and swapped Firefox
        # out); MemoryMin is the hard part of it.
        "systemd/user/app.slice.d/memory-low.conf".text = ''
          [Slice]
          MemoryLow=8G
          MemoryMin=6G
        '';
        "systemd/user/session.slice.d/memory-low.conf".text = ''
          [Slice]
          MemoryLow=1G
        '';
      };
  };

  programs.keepassxc = {
    enable = true;
    # Keep this disabled so KeePassXC can manage its own XDG autostart entry
    # through the in-app startup setting.
    autostart = false;
  };

  my.blenderMcp = {
    enable = true;
    blenderPackage = pkgs.nixpkgs-unstable.blender;
  };

  # Disabled 2026-12: unused. Before re-enabling, note newer Gas City only accepts bd 1.3/1.4.
  my.gascity = {
    enable = false;
    supervisor.installOnActivation = true;
  };

  # 2026-04-29 new default path is this. before switching to this, I did:
  # > To migrate to the XDG path, move `~/.mozilla/firefox` to
  # > `$XDG_CONFIG_HOME/mozilla/firefox` and remove the old directory.
  # > Native messaging hosts are not moved by this option change.
  programs.firefox.configPath = "${config.xdg.configHome}/mozilla/firefox";

  home = {
    packages =
      # bound packages
      [ kache ]
      ++
        # packages from stable
        (with pkgs; [
          # compile stuff, for convenience I guess; but generally want to get rid of it
          ccache
          gcc
          gdb

          # 2026-06-25 I give in. _Everything_ seems to need this...
          nodejs
          # yarn/pnpm shims that use the version a project's `packageManager` pins; wins over nodejs's bundled corepack
          (pkgs.lib.hiPrio corepack)

          # AI etc.
          # 2026-04-02 broken until https://nixpk.gs/pr-tracker.html?pr=505911
          # claude-code
          my-custom-packages.mex

          # messengers
          telegram-desktop
          discord
          # slack
          # fix for screen sharing (hopefully), from https://discourse.nixos.org/t/slack-screensharing-gnome-wayland/35585/8
          # (slack.overrideAttrs (oldAttrs: rec {
          #   # version = "4.35.126";
          #   # src = pkgs.fetchurl {
          #   #   url =
          #   #     "https://downloads.slack-edge.com/releases/linux/${version}/prod/x64/slack-desktop-${version}-amd64.deb";
          #   #   sha256 = "sha256-ldFASntF8ygu657WXwk/XlpHzB+S9x8SjAOjjDKsvCs=";
          #   # };
          #
          #   fixupPhase = ''
          #     sed -i -e 's/,"WebRTCPipeWireCapturer"/,"LebRTCPipeWireCapturer"/' $out/lib/slack/resources/app.asar
          #
          #     rm $out/bin/slack
          #     makeWrapper $out/lib/slack/slack $out/bin/slack \
          #       --prefix XDG_DATA_DIRS : $GSETTINGS_SCHEMAS_PATH \
          #       --suffix PATH : ${lib.makeBinPath [ pkgs.xdg-utils ]} \
          #       --add-flags "--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations,WebRTCPipeWireCapturer"
          #   '';
          # }))
          # element-desktop # known bug: https://github.com/NixOS/nixpkgs/issues/120228

          # rust tools
          (pkgs.callPackage ./cargo-build-slice.nix { })
          cargo-edit
          cargo-nextest
          cargo-binstall
          cargo-cache
          cargo-watch
          cargo-dist
          cargo-release
          sccache

          # misc
          zellij
          # texlive.combined.scheme-full
          # zotero
          # my-custom-packages.llm-wiki
          # protonvpn-cli
          my-custom-packages.tiled-xcb
          nixpkgs-unstable.process-compose
          my-custom-packages.mgba-xcb

          # gaming (/gamedev)
          itch

          # hardware stuff
          # v4l-utils # webcam utils
          radeontop
          amdgpu_top
        ])
      ++
        # packages from nixpkgs-unstable
        (with pkgs.nixpkgs-unstable; [
          # work/office tools
          gridcraft # 2026-10-23 not yet cached, use to check: `nix path-info --store https://cache.nixos.org "$(nix eval --raw github:nixos/nixpkgs/nixpkgs-unstable#gridcraft.outPath)" &>/dev/null && echo cached || echo "not cached"`
          wordcraft
          soundcraft
          deckcraft
          pdfcraft
          photocraft
        ])
      ++
        # packages from master
        (with pkgs.master; [ ])
      ++
        # packages from other nixpkgs branches
        [
          pkgs.nix-alien
        ];

    # use locally-built `marker` if available
    sessionPath = [
      # "$HOME/gits/Marker/src-tauri/target/release"
    ];

    sessionVariables = {
      EDITOR = "nvim";

      # can also put this into ~/.cargo/config.toml, but I don't have this on all systems atm.
      # ref: https://github.com/mozilla/sccache?tab=readme-ov-file#usage
      RUSTC_WRAPPER = rustcWrapper;
      SCCACHE_CACHE_SIZE = "50G";
    };

    stateVersion = "22.11";
  };

  # Builds (cargo wrapper, sccache) run here; the name makes it a child of the stock
  # background.slice (CPUWeight=30), so they yield CPU to app.slice and session.slice.
  # MemoryHigh throttles and reclaims inside the slice (cache first, then its own swap)
  # before builds push the desktop out; sized to what is left next to app.slice and the
  # 4 GiB ARC (default.nix). A gate's test build peaked at ~13 GiB without it.
  # MemoryHigh alone is overshot by parallel link bursts (desktop livelock 2026-12-12,
  # nixos-mhz); MemoryMax OOM-kills inside the slice and systemd stops that cargo scope.
  systemd.user.slices.background-build = {
    Unit.Description = "Background build jobs";
    Slice = {
      AllowedCPUs = buildCpusRestricted;
      MemoryHigh = "10G";
      MemoryMax = "13G";
      MemorySwapMax = "4G";
    };
  };

  # Separate from the swayidle in niri.nix: with logind support, swayidle disables its
  # timeouts while any logind idle inhibitor (noctalia Caffeine) is held.
  systemd.user.services.build-cpu-idle = {
    Unit = {
      Description = "Give background-build.slice all CPUs while the session is idle";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      ConditionEnvironment = "WAYLAND_DISPLAY";
    };

    Service = {
      # Restricted is the safe default whenever this service is not running.
      ExecStartPre = "-${restrictBuildCpus}";
      ExecStart = "${
        pkgs.swayidle.override { systemdSupport = false; }
      }/bin/swayidle -w timeout 300 '${setBuildCpus "0-15"}' resume '${restrictBuildCpus}'";
      ExecStopPost = "-${restrictBuildCpus}";
      Restart = "on-failure";
      RestartSec = "5s";
    };

    Install.WantedBy = [ "graphical-session.target" ];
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
    Unit.Description = "kache compiler cache daemon";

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
      ExecStart = "${pkgs.python3}/bin/python3 -u ${../../bin/sccache-token-guard} /sys/fs/cgroup/user.slice/user-%U.slice/user@%U.service/background.slice/background-build.slice/sccache.service";
      Restart = "on-failure";
      RestartSec = "5s";
    };

    Install.WantedBy = [ "default.target" ];
  };

  my.nixProfileSnapshot = {
    enable = true;
    hostName = "nixos-work";
    watchPath = "/nix/var/nix/profiles/per-user/${config.home.username}";
  };
}
