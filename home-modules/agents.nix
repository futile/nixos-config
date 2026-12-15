{
  config,
  pkgs,
  thisFlakePath,
  ...
}:
{
  # Skills CLI (https://skills.sh/); installs into ~/.agents/skills next to the skills below.
  home.packages = [ pkgs.skills ];

  home.file.".agents/skills/find-skills".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/agents/skills/find-skills";

  home.file.".agents/skills/design-mockup".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/agents/skills/design-mockup";

  home.file.".agents/skills/spark-delegate".source =
    config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/agents/skills/spark-delegate";
}
