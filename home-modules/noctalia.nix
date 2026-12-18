# Noctalia v5 config: shared defaults plus per-host settings, and the GUI's
# override file linked into the repo so GUI changes show up as git diffs.
#
# Noctalia loads ~/.config/noctalia/*.toml alphabetically, then the state
# settings.toml on top. Lists are replaced whole by later layers.
{
  config,
  lib,
  thisFlakePath,
  ...
}:
let
  cfg = config.my.noctalia;
  link = config.lib.file.mkOutOfStoreSymlink;
in
{
  options.my.noctalia.hostDir = lib.mkOption {
    type = lib.types.str;
    example = "/home/felix/nixos/dotfiles/noctalia/hosts/nixos-home";
    description = "Repo directory holding this host's config.toml and settings.toml.";
  };

  config = {
    xdg.configFile."noctalia/00-shared.toml".source =
      link "${thisFlakePath}/dotfiles/noctalia/shared.toml";
    xdg.configFile."noctalia/50-host.toml".source = link "${cfg.hostDir}/config.toml";
    # Custom palettes, selected with [theme] source = "custom" and custom_palette = "<file name>".
    xdg.configFile."noctalia/palettes".source = link "${thisFlakePath}/dotfiles/noctalia/palettes";
    # Local plugins ("local" source), enabled with [plugins] enabled = [ "<author>/<plugin>" ].
    xdg.dataFile."noctalia/plugins".source = link "${thisFlakePath}/dotfiles/noctalia/plugins";

    # Noctalia writes GUI changes through this symlink into the repo. Keep its
    # `config_version` line: without it Noctalia re-runs all migrations on the file.
    # force: replaces the pre-existing regular file on first activation.
    xdg.stateFile."noctalia/settings.toml" = {
      source = link "${cfg.hostDir}/settings.toml";
      force = true;
    };
    # Keeps keys that change with daily use (the theme mode) out of git, see .gitattributes.
    # Relative path: git runs filters from the top of the working tree.
    programs.git.settings.filter.noctalia-settings.clean =
      "awk -f scripts/git-clean-noctalia-settings.awk";
  };
}
