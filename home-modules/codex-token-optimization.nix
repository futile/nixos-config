{
  config,
  pkgs,
  thisFlakePath,
  ...
}:
{
  home.packages = with pkgs; [
    my-custom-packages.context-mode
    # Serena is disabled (2026-12); see home-modules/serena.nix to re-enable.
    # my-custom-packages.serena
  ];

  home.file.".codex/hooks.json".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/codex/hooks.json";
}
