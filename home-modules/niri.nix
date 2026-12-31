# NOTE: NEEDS NIRI AS A PACKAGE THROUGH REGULAR NIXOS
{
  config,
  lib,
  pkgs,
  thisFlakePath,
  # flake-inputs,
  ...
}:
let
  # swaylock but with fancy background-blurring effect
  swaylockPkg = pkgs.swaylock-effects;
in
{
  options.my.niri.hostConfig = lib.mkOption {
    type = lib.types.str;
    example = "/home/felix/nixos/dotfiles/niri/hosts/nixos-home.kdl";
    description = "Per-host niri config, included last by dotfiles/niri/config.kdl as host.kdl.";
  };

  config = {
    xdg = {
      enable = true;

      # Files, not the whole dir: ~/.config/niri also holds Noctalia's generated noctalia.kdl.
      configFile."niri/config.kdl".source =
        config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/niri/config.kdl";
      configFile."niri/host.kdl".source = config.lib.file.mkOutOfStoreSymlink config.my.niri.hostConfig;

      configFile."waybar".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/dotfiles/waybar/";

      # configFile."waybar".source = flake-inputs.waybar-WaybarTheme;
    };

    # Home Manager keeps an old whole-dir link when the new generation has a dir there,
    # and would then place host.kdl inside the repo.
    # shortcut: one-time migration; drop once every host has switched past it.
    home.activation.niriUnlinkConfigDir =
      lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
        ''
          if [[ -L "$HOME/.config/niri" ]]; then
            run rm "$HOME/.config/niri"
          fi
        '';

    home.packages =
      with pkgs;
      [
        playerctl
        brightnessctl
        xwayland-satellite
        wlogout
        wl-clipboard
        networkmanagerapplet

        # wallpaper stuff
        mpvpaper
        # 2.8 still calls itself 2.7, which nixpkgs now rejects. Back to plain `waypaper` once
        # nixos-unstable includes https://github.com/NixOS/nixpkgs/pull/607469
        (waypaper.overridePythonAttrs {
          postPatch = ''
            substituteInPlace waypaper/__main__.py --replace-fail '"2.7"' '"2.8"'
          '';
        })

        # `blueman` installed through `services.blueman.enable`
      ]
      ++ [ swaylockPkg ];

    programs.rofi = {
      enable = true;
      plugins = with pkgs; [
        rofi-games
      ];
    };

    programs.waybar = {
      # disabled for noctalia-shell
      enable = false;

      systemd = {
        enable = true;
      };
    };

    home.sessionVariables = {
      # for discord etc.
      NIXOS_OZONE_WL = "1";

      # fix Tiled, Mgba, and other QT apps.
      # 2026-07-04 need to apply this to individual apps or things go awry.
      # QT_QPA_PLATFORM = "xcb";

      # Qt only reads the portal's light/dark setting with its GNOME theme. Under niri
      # (XDG_CURRENT_DESKTOP=niri) it falls back to a generic theme that never reports
      # dark mode, so e.g. Telegram's "system" night mode ignores Noctalia.
      QT_QPA_PLATFORMTHEME = "gnome";

      # rofi dialog showing the caller's reason (SUDO_PROMPT) and the sudo command line.
      SUDO_ASKPASS = "${thisFlakePath}/bin/sudo-askpass-rofi";
    };

    services.swayidle = {
      enable = true;

      timeouts = [ ];

      events = {
        # Stopping the rclone FUSE mount avoids suspend hanging while freezing user.slice
        # (see `fs.fuse.max_request_timeout` in hosts/nixos-work/default.nix).
        "before-sleep" =
          "/run/current-system/sw/bin/noctalia msg session lock; /run/current-system/sw/bin/systemctl --user stop rclone-gdrive";
        "after-resume" = "/run/current-system/sw/bin/systemctl --user start rclone-gdrive";
      };
    };
  };
}
