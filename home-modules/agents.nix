{
  config,
  flake-inputs,
  pkgs,
  system,
  thisFlakePath,
  ...
}:
{
  home.packages = [
    # Skills CLI (https://skills.sh/); installs into ~/.agents/skills next to the skills below.
    pkgs.skills
    # Agent-facing tools any harness (Pi, Codex) uses; see dotfiles/agents/AGENTS.md.
    pkgs.rtk
    flake-inputs.codebase-memory-mcp.packages.${system}.default
    pkgs.my-custom-packages.mex
  ];

  home.file.".agents/skills/find-skills".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/agents/skills/find-skills";

  home.file.".agents/skills/design-mockup".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/agents/skills/design-mockup";

  home.file.".agents/skills/spark-delegate".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/agents/skills/spark-delegate";
}
