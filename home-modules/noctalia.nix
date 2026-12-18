# Noctalia v5 config: shared defaults plus per-host settings, and the GUI's
# override file linked into the repo so GUI changes show up as git diffs.
#
# Noctalia loads ~/.config/noctalia/*.toml alphabetically, then the state
# settings.toml on top. Lists are replaced whole by later layers.
{
  config,
  lib,
  pkgs,
  thisFlakePath,
  ...
}:
let
  cfg = config.my.noctalia;
  link = config.lib.file.mkOutOfStoreSymlink;
  # After a filtered key changes the file size, `git status` lists settings.toml as modified
  # although the filtered content is unchanged (git then skips the clean filter). Re-adding
  # the file refreshes git's cached size; this only happens when it stages nothing.
  refreshIndex = pkgs.writeShellApplication {
    name = "noctalia-settings-refresh-index";
    runtimeInputs = [
      config.programs.git.package
      pkgs.gawk
    ];
    text = ''
      cd ${lib.escapeShellArg cfg.hostDir}
      if [ "$(git hash-object --path=settings.toml settings.toml)" = "$(git rev-parse :./settings.toml)" ]; then
        # A failure means another git command holds the index lock; the next change retries.
        git add settings.toml || true
      fi
    '';
  };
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
    systemd.user.paths.noctalia-settings-refresh-index = {
      Unit.Description = "Watch Noctalia's settings.toml for changes git filters out";
      Path.PathChanged = "${cfg.hostDir}/settings.toml";
      Install.WantedBy = [ "default.target" ];
    };
    systemd.user.services.noctalia-settings-refresh-index = {
      Unit.Description = "Clear git's stale modified state of Noctalia's settings.toml";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe refreshIndex;
      };
    };
  };
}
