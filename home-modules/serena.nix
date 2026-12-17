# Serena is currently disabled (2026-12). To re-enable:
# - import this module and set `my.serena` in the host's home.nix (see hosts/nixos-work/home.nix),
# - add `my-custom-packages.serena` back to home-modules/codex-token-optimization.nix,
# - drop `"disabled": true` from serena in dotfiles/pi/hosts/<host>/mcp-adapter.json,
# - for Codex: uncomment [mcp_servers.serena] in its config.toml and restore the
#   `serena-hooks activate|cleanup --client=codex` hooks in dotfiles/codex/hooks.json,
# - restore the Serena lines in dotfiles/agents/AGENTS.md (Tools section).
# The package pins Serena itself (custom-packages/serena-with-editor-tools.nix).
{
  config,
  lib,
  ...
}:
let
  cfg = config.my.serena;
in
{
  options.my.serena = {
    configYml = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional host-specific Serena serena_config.yml source path.";
    };

    globalMemoriesDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional host-specific Serena global memories source directory.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.configYml != null) {
      home.file.".serena/serena_config.yml" = {
        source = config.lib.file.mkOutOfStoreSymlink cfg.configYml;
        force = true;
      };
    })

    (lib.mkIf (cfg.globalMemoriesDir != null) {
      home.file.".serena/memories/global" = {
        source = config.lib.file.mkOutOfStoreSymlink cfg.globalMemoriesDir;
        force = true;
      };
    })
  ];
}
