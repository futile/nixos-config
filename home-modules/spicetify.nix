# Spotify patched by Spicetify (spicetify-nix), with Noctalia's colours applied live.
#
# Noctalia's community templates for Spicetify run `spicetify apply`, which cannot patch
# Spotify in the read-only Nix store. Instead:
# - Noctalia renders the vendored extension dotfiles/spicetify/noctalia.js as a user
#   template without hooks, into `rendered` below.
# - The extension file inside the built Spotify is a symlink to `rendered`.
# - The extension re-reads its own file every 5 s, so a theme or light/dark change shows
#   in a running Spotify. Toggle it in Spotify's profile menu: "Noctalia colors".
# To update the extension, copy a newer spicetify-noctalia/noctalia.js from
# github:noctalia-dev/community-templates over the vendored file.
{
  config,
  lib,
  pkgs,
  flake-inputs,
  ...
}:
let
  rendered = "${config.xdg.configHome}/spicetify/Extensions/noctalia.js";
in
{
  imports = [ flake-inputs.spicetify-nix.homeManagerModules.default ];

  programs.spicetify = {
    enable = true;
    # Placeholder for the build; replaced by the symlink below.
    enabledExtensions = [
      {
        src = pkgs.writeTextDir "noctalia.js" "";
        name = "noctalia.js";
      }
    ];
    # postFixup runs after spicetify-nix patches Spotify in postInstall.
    spotifyPackage = pkgs.spotify.overrideAttrs (old: {
      postFixup = (old.postFixup or "") + ''
        ext="$out/share/spotify/Apps/xpui/extensions/noctalia.js"
        test -e "$ext"
        ln -sf ${lib.escapeShellArg rendered} "$ext"
      '';
    });
  };

  # Loaded between 00-shared.toml and 50-host.toml.
  xdg.configFile."noctalia/30-spicetify.toml".text = ''
    [theme.templates.user.spicetify]
    input_path = "${../dotfiles/spicetify/noctalia.js}"
    output_path = "${rendered}"
  '';
}
