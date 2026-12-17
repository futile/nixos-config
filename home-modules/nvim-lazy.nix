{
  config,
  pkgs,
  thisFlakePath,
  flake-inputs,
  system,
  ...
}:
let
  my-neovide = pkgs.symlinkJoin {
    name = "neovide";
    paths = [ pkgs.neovide ];
    buildInputs = [ pkgs.makeWrapper ];
    # start neovide with `--fork --frame=none --maximized`
    # `home.sessionVariables` aren't picked up by graphical environments :(
    postBuild = ''
      wrapProgram $out/bin/neovide \
        --set-default NEOVIDE_FRAME "none" \
        --set-default NEOVIDE_FORK "1" \
        --set-default NEOVIDE_MAXIMIZED "1"
    '';
  };
in
{
  programs.neovim = {
    enable = true;
    extraPackages = pkgs.lib.my.editorTools ++ (pkgs.lib.optionals pkgs.stdenv.isLinux [ pkgs.xsel ]);

    # 2026-01-30 breaks with new auto-generated `init.lua`, because I'm symlinking my own one.
    # see https://github.com/nix-community/home-manager/blob/475921375def3eb930e1f8883f619ff8609accb6/modules/misc/news/2026/01/2026-01-25_19-00-28.nix
    # extraLuaPackages = luaPkgs: with luaPkgs; [ sqlite ];

    # dunno how to do this together with lazyvim :/
    # extraLuaConfig = ''
    #   -- bootstrap lazy.nvim, LazyVim and your plugins
    #   require("config.lazy")
    # '';
    # plugins = [
    #   (builtins.trace pkgs.vimPlugins.nvim-treesitter.withAllGrammars.type pkgs.vimPlugins.nvim-treesitter.withAllGrammars)
    # ];

    # 2026-04-09 adopting these since they are new defaults, silences warning
    withRuby = false;
    withPython3 = false;

    # 2026-04-21 See https://github.com/nix-community/home-manager/commit/565e5349208fe7d0831ef959103c9bafbeac0681
    sideloadInitLua = true;

    # snacks.picker loads sqlite via LuaJIT ffi for frecency/history; read in `lua/plugins/base.lua`
    extraWrapperArgs = [
      "--set"
      "SNACKS_SQLITE3_PATH"
      "${pkgs.lib.getLib pkgs.sqlite}/lib/libsqlite3.so"
    ];
  };

  home.packages = [
    my-neovide

    pkgs.nvimpager

    # required since LazyVim 15
    pkgs.tree-sitter
  ];

  xdg = {
    enable = true;
    configFile."nvim".source = config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/nvim";

    # 2026-01-30 breaks with new auto-generated `init.lua`, because I'm symlinking my own one.
    # see https://github.com/nix-community/home-manager/blob/475921375def3eb930e1f8883f619ff8609accb6/modules/misc/news/2026/01/2026-01-25_19-00-28.nix
    configFile."nvim/init.lua".enable = false;
  };

  # home.file = {
  #   ".cache/nvim/codeium/bin/1.2.90/language_server_linux_x64".source = "${pkgs.codeium}/bin/codeium_language_server";
  # };
}
