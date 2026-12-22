{
  config,
  lib,
  pkgs,
  flake-inputs,
  thisFlakePath,
  ...
}:
let
  flakeRoot = flake-inputs.self.outPath;
in
{
  imports =
    let
      home-modules = "${flakeRoot}/home-modules";
    in
    [
      "${home-modules}/base.nix"
      "${home-modules}/shell-common.nix"
      "${home-modules}/helix.nix"
      "${home-modules}/git.nix"
      "${home-modules}/git-extra.nix"
      # "${home-modules}/gitbutler.nix" # always builds from scratch, too annoying
      "${home-modules}/jj.nix"
      "${home-modules}/agents.nix"
      # Pi itself is installed with `nix profile`; this links its config.
      "${home-modules}/pi.nix"
      "${home-modules}/dev-tools.nix"
      "${home-modules}/nix-profile-snapshot.nix"
      "${home-modules}/keepassxc.nix"
      "${home-modules}/fish.nix"
      "${home-modules}/nushell.nix"
      "${home-modules}/desktop-common.nix"
      "${home-modules}/desktop-gdrive.nix"
      "${home-modules}/signal-desktop.nix"
      "${home-modules}/halloy.nix"
      "${home-modules}/gammastep.nix"
      "${home-modules}/niri.nix"
      "${home-modules}/noctalia.nix"
      "${home-modules}/vivaldi.nix"
      "${home-modules}/firefox.nix"
      "${home-modules}/zoom.nix"
      "${home-modules}/kitty.nix"
      "${home-modules}/wezterm.nix"
      # "${home-modules}/doom-emacs.nix"
      "${home-modules}/nvim-lazy.nix"
      "${home-modules}/sbt.nix"
      "${home-modules}/zellij.nix"
      "${home-modules}/yazi.nix"
      "${home-modules}/mpv.nix"
      "${home-modules}/vscode.nix"
      # caused rebuilding..
      # "${home-modules}/zed-editor.nix"
    ];

  home = {
    packages =
      # bound packages
      [ ]
      ++
        # packages from stable
        (with pkgs; [
          # compile stuff, for convenience I guess; but generally want to get rid of it
          ccache
          gcc
          gdb

          # AI etc.
          claude-code

          # messengers
          telegram-desktop
          discord
          slack
          # element-desktop # known bug: https://github.com/NixOS/nixpkgs/issues/120228 # don't use it currently

          # The beads databases live on nixos-work; this runs `bd` there.
          (writeShellScriptBin "bd" ''exec ${python3}/bin/python3 ${../../bin/bd-remote} client nixos-work "$@"'')

          # rust tools: see home-modules/dev-tools.nix

          # misc
          zellij
          # texlive.combined.scheme-full
          # zotero # disable due to CVE-2023-5217 in ‘zotero-6.0.27’

          proton-vpn
          proton-vpn-cli

          # hardware stuff
          v4l-utils # webcam utils
        ])
      ++
        # packages from other nixpkgs branches
        [ ];

    sessionVariables = {
      EDITOR = "nvim";
    };

    stateVersion = "22.05";
  };

  my.nixProfileSnapshot = {
    enable = true;
    hostName = "nixos-home";
    watchPath = "/nix/var/nix/profiles/per-user/${config.home.username}";
  };

  my.noctalia.hostDir = "${thisFlakePath}/dotfiles/noctalia/hosts/nixos-home";
  my.niri.hostConfig = "${thisFlakePath}/dotfiles/niri/hosts/nixos-home.kdl";
  my.kitty.hostConfig = "${thisFlakePath}/dotfiles/kitty/hosts/nixos-home.conf";

  my.pi = {
    enable = true;
    settingsJson = "${thisFlakePath}/dotfiles/pi/hosts/nixos-home/settings.json";
    mcpAdapterJson = "${thisFlakePath}/dotfiles/pi/hosts/nixos-home/mcp-adapter.json";
    agentsJson = "${thisFlakePath}/dotfiles/pi/hosts/nixos-home/agents.json";
  };

  # Keep the profile where it is (home.stateVersion < 26.05 default). To adopt the XDG path,
  # move ~/.mozilla/firefox to ~/.config/mozilla/firefox and set the path as on nixos-work.
  programs.firefox.configPath = ".mozilla/firefox";

  # GNOME is Wayland-only now, so the old `xset r rate 150 30` service is gone.
  # niri sets its own repeat in dotfiles/niri/config.kdl.
  dconf.settings."org/gnome/desktop/peripherals/keyboard" = {
    delay = lib.hm.gvariant.mkUint32 150;
    repeat-interval = lib.hm.gvariant.mkUint32 33; # ~30/s
  };
}
