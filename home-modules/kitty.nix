{
  config,
  lib,
  pkgs,
  flake-inputs,
  thisFlakePath,
  ...
}:
{
  options.my.kitty.hostConfig = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "/home/felix/nixos/dotfiles/kitty/hosts/nixos-home.conf";
    description = "Per-host kitty config, included last by dotfiles/kitty/kitty.conf as host.conf.";
  };

  config.home.packages = pkgs.lib.optionals pkgs.stdenv.isLinux [ pkgs.kitty ];

  config.xdg = pkgs.lib.mkIf pkgs.stdenv.isLinux {
    enable = true;

    configFile."kitty/kitty.conf".source =
      config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/kitty/kitty.conf";
    # Kitty/Noctalia notification history cleanup; see
    # docs/superpowers/plans/2026-06-04-kitty-noctalia-notification-footers.md.
    configFile."kitty/notifications.py".source =
      config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/kitty/notifications.py";
    configFile."kitty/codex-noctalia-watcher.py".source =
      config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/kitty/codex-noctalia-watcher.py";
    configFile."kitty/themes/lume.conf".source = flake-inputs.lume-theme + "/terminals/kitty/lume.conf";
    configFile."kitty/host.conf" = lib.mkIf (config.my.kitty.hostConfig != null) {
      source = config.lib.file.mkOutOfStoreSymlink config.my.kitty.hostConfig;
    };
  };
}
