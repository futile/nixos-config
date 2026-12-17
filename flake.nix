{
  description = "Full Flake Panic!";

  inputs = {
    # nixpkgs = { url = "github:nixos/nixpkgs/nixos-23.05"; };
    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };

    # disabling this cause cause it's the same as `nixpkgs` atm (and it uses storage/network DL)
    # nixpkgs-unstable = { url = "github:nixos/nixpkgs/nixos-unstable"; };
    # nixpkgs-unstable = nixpkgs; # requires `inputs = rec {`. works, but duplicates the input, doesn't reference it

    nixpkgs-pkgs-unstable = {
      url = "github:nixos/nixpkgs/nixpkgs-unstable";
    };

    # disabling this cause I don't need it currently (and it uses storage/network DL)
    # nixpkgs-master = { url = "github:nixos/nixpkgs/master"; };

    # disabling this cause I didn't have a ~/gits/nixpkgs lying around
    # nixpkgs-local = { url = "/home/felix/gits/nixpkgs"; };

    # for emacsGcc; see https://gist.github.com/mjlbach/179cf58e1b6f5afcb9a99d4aaf54f549
    # emacs-overlay = {
    #   url = "github:nix-community/emacs-overlay";
    # };

    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
    };

    home-manager = {
      # url = "github:nix-community/home-manager/release-23.05";
      url = "github:nix-community/home-manager";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };

    nix-alien = {
      url = "github:thiagokokada/nix-alien";
      # Used through its overlay (core.nix), so no separate nixpkgs instance is evaluated.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lumine-capture = {
      url = "github:Netflate/LumineCapture";
      # Used through its overlay (core.nix); it repackages a prebuilt .deb, so nothing compiles.
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # hyprland = {
    #   url = "git+https://github.com/hyprwm/Hyprland?submodules=1";
    #   inputs = {
    #     nixpkgs.follows = "nixpkgs";
    #   };
    # };

    # nixos-cosmic = {
    #   url = "github:lilyinstarlight/nixos-cosmic";
    #   # Should be the other way around (according to README.md), but don't wanna for now.
    #   # Also, this causes local rebuilds :)
    #   # inputs.nixpkgs.follows = "nixpkgs";
    # };

    noctalia = {
      # Keep upstream's nixpkgs so the package matches its Cachix builds.
      url = "github:noctalia-dev/noctalia/cachix";
    };

    fish-foreign-env = {
      url = "github:oh-my-fish/plugin-foreign-env";
      flake = false;
    };

    fish-puffer-fish = {
      url = "github:nickeb96/puffer-fish";
      flake = false;
    };

    fish-tide = {
      url = "github:IlanCosman/tide";
      flake = false;
    };

    pi-infinite-context = {
      url = "git+https://github.com/fdietze/pi-infinite-context?rev=9ece14963f693fd6be4f32536aa2436e42d75810";
      flake = false;
    };

    # Fork of the bash-async package from Jonghakseo/pi-extension with /reload, jobs-signal and command-display changes.
    pi-bash-async = {
      url = "github:futile/pi-bash-async";
      flake = false;
    };

    pi-actor-subagents = {
      url = "git+https://github.com/fdietze/pi-actor-subagents?rev=6fa47dad8e66bca3e5cf0fcb94fde771e3536637";
      flake = false;
    };

    pi-claude-auth = {
      url = "git+https://github.com/fdietze/pi-claude-auth?rev=941e6d54ab06fe204dd2a702e902965f9e649358";
      flake = false;
    };

    codebase-memory-mcp = {
      # Temporary mimalloc startup fix; upstream: github:DeusData/codebase-memory-mcp
      url = "github:futile/codebase-memory-mcp/be9fcc827eacca13eb589b690008df5a33c38dcc";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # doom-emacs = {
    #   url = "github:hlissner/doom-emacs";
    #   flake = false;
    # };

    wezterm-embark = {
      url = "github:dmshvetsov/wezterm-embark-theme";
      flake = false;
    };

    lume-theme = {
      url = "github:danfry1/lume";
      flake = false;
    };

    # wezterm-git.url = "github:wez/wezterm?dir=nix";

    # mac-app-util.url = "github:hraban/mac-app-util";

    # https://kainctl.github.io/isd/
    isd = {
      url = "github:isd-project/isd";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };

    serena = {
      url = "github:oraios/serena/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # cf-engineering-nixpkgs = {
    #   url = "git+ssh://git@bitbucket.cfdata.org/~terin/engineering-nixpkgs";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      ...
    }@inputs:
    let
      # base modules that will commonly be used by all systems
      baseModules = [
        # core stuff (overlays, nix config, flake registry, nix path, etc.)
        ./modules/core.nix

        # opt-in Rust compiler caching for local source builds
        ./modules/sccache.nix

        # `lib.my`
        ./modules/lib-my.nix

        # load cachix caches; generated through `cachix use -m nixos <cache-name>`
        ./cachix.nix
      ];
      system = "x86_64-linux";
      pkgsForSystem = nixpkgs.legacyPackages.${system};
      pkgsForSystemAllowUnfree = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      withRustSccache =
        package:
        if pkgsForSystem.stdenv.hostPlatform.isLinux then
          package.overrideAttrs (oldAttrs: {
            nativeBuildInputs = (oldAttrs.nativeBuildInputs or [ ]) ++ [
              pkgsForSystem.sccache
            ];
            env = (oldAttrs.env or { }) // {
              RUSTC_WRAPPER = nixpkgs.lib.getExe pkgsForSystem.sccache;
              SCCACHE_DIR = "/var/cache/ccache/sccache";
            };
            preBuild = ''
              mkdir -p "$SCCACHE_DIR"
            ''
            + (oldAttrs.preBuild or "");
          })
        else
          package;
    in
    {
      packages.${system} = {
        # these are here mostly for debugging, for actual use I base on the `nixpkgs`-instance of a configured system, see overlay in `core.nix`.
        codebase-memory-mcp = inputs.codebase-memory-mcp.packages.${system}.default;
        context-mode = pkgsForSystemAllowUnfree.callPackage ./custom-packages/context-mode.nix { };
        gascity = pkgsForSystem.callPackage ./custom-packages/gascity.nix { };
        llm-wiki = withRustSccache (pkgsForSystem.callPackage ./custom-packages/llm-wiki.nix { });
        mcp-for-blender = pkgsForSystem.callPackage ./custom-packages/mcp-for-blender.nix { };
        mex = pkgsForSystem.callPackage ./custom-packages/mex.nix { };
        phinger-cursors-extended =
          pkgsForSystem.callPackage ./custom-packages/phinger-cursors-extended.nix
            { };
        serena = pkgsForSystem.callPackage ./custom-packages/serena-with-editor-tools.nix {
          serenaInput = inputs.serena;
          editorTools = import ./modules/editor-tools.nix pkgsForSystem;
        };
        serena-custom = pkgsForSystem.callPackage ./custom-packages/serena-custom.nix {
          editorTools = import ./modules/editor-tools.nix pkgsForSystem;
        };
      };

      nixosConfigurations.nixos-home = nixpkgs.lib.nixosSystem {
        inherit system;

        # forward flake-inputs to module arguments
        specialArgs = {
          flake-inputs = inputs;
          inherit system;
        };

        modules = baseModules ++ [
          # keeping around for when I need to override 1 or more packages again
          (
            {
              config,
              flake-inputs,
              system,
              ...
            }:
            {
              nixpkgs.overlays = [
                (_: _: {
                  # override until https://nixpk.gs/pr-tracker.html?pr=356292 is in nixos-unstable
                  neovide = flake-inputs.nixpkgs-pkgs-unstable.legacyPackages.${system}.neovide;
                })
              ];
            }
          )

          # "draw the rest of the owl"
          ./hosts/nixos-home
        ];
      };

      nixosConfigurations.nixos-work = nixpkgs.lib.nixosSystem {
        inherit system;

        # forward flake-inputs to module arguments
        specialArgs = {
          flake-inputs = inputs;
          inherit system;
        };

        modules = baseModules ++ [
          # "draw the rest of the owl"
          ./hosts/nixos-work

          # noctalia module to add the package
          (
            {
              config,
              lib,
              flake-inputs,
              system,
              ...
            }:
            {
              # required by noctalia, see https://docs.noctalia.dev/getting-started/nixos/#_top
              networking.networkmanager.enable = true;
              hardware.bluetooth.enable = true;
              services.upower.enable = true;

              services.tuned.enable = true;
              # need to force this off so noctalia can get its `tuned`
              services.auto-cpufreq.enable = lib.mkForce false;
              services.tlp.enable = false;

              # for calendar support, see https://docs.noctalia.dev/getting-started/nixos/#calendar-events-support
              services.gnome.evolution-data-server.enable = true;

              environment.systemPackages = [ flake-inputs.noctalia.packages.${system}.default ];
            }
          )

          # use wezterm from git, because unstable currently fails to start on wayland
          # (
          #   {
          #     config,
          #     flake-inputs,
          #     system,
          #     ...
          #   }:
          #   {
          #     nixpkgs.overlays = [
          #       (final: prev: { wezterm = flake-inputs.wezterm-git.packages.${prev.system}.default; })
          #     ];
          #   }
          # )
        ];
      };

      # Currently unused (no macOS machine); kept as reference for a future one.
      # For a new macOS setup, import `inputs.nixpkgs-pkgs-unstable` here instead of `nixpkgs`:
      # nixos-unstable is gated on NixOS tests only, not darwin builds, while nixpkgs-unstable
      # is gated on darwin builds too (fewer uncached/broken packages). Its home-manager input
      # follows `nixpkgs`, so check home-manager compatibility when switching.
      homeConfigurations."frath" = home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          system = "aarch64-darwin";

          config = {
            # explicitly manage which unfree packages I allow in this config
            allowUnfreePredicate =
              pkg:
              builtins.elem (nixpkgs.lib.getName pkg) [
                "spotify" # allowed + need music
                "sublime-merge" # unfree license, but explicitly has an "unrestricted evaluation period", i.e., no time limit
                "tableplus" # unfree, but has tab-/window-limit in the free version, that's it
                "gitbutler" # unfree, but free for individual developers, plus no pricing exists yet (2025-03-24)
                "vault" # unfree, but we use this at CF (2025-04-09)
                "vault-bin" # unfree, but we use this at CF (2025-04-09)
              ];
          };

          overlays = [
            (final: prev: {
              my-custom-packages = {
                agent-safehouse = final.callPackage ./custom-packages/agent-safehouse.nix { };
                gascity = final.callPackage ./custom-packages/gascity.nix { };
              };
            })

            (final: prev: {
              lib = prev.lib // {
                my = {
                  editorTools = (
                    with final;
                    [
                      # misc
                      jq
                      editorconfig-core-c
                      prettier
                      taplo

                      # markdown
                      multimarkdown
                      markdownlint-cli2
                      # 2026-02-02 tries to build swift, don't wanna
                      # marksman

                      # shell
                      shfmt
                      shellcheck

                      # python
                      black
                      python3Packages.pyflakes
                      python3Packages.isort
                      pyright

                      # nix
                      nil # nix lsp
                      nixd # better nix lsp?
                      nixfmt
                      statix

                      # go
                      gopls
                      gotools
                      gofumpt
                      gomodifytags
                      impl
                      golangci-lint

                      # tex
                      # texlab

                      # typst
                      typstyle
                      # typst-live
                      tinymist

                      # scala
                      metals

                      # dhall
                      # dhall-lsp-server # currently (2023-08-19) broken

                      # lua
                      stylua
                      lua-language-server

                      # jsonls
                      vscode-json-languageserver

                      # js/ts (:
                      vtsls
                    ]
                  );

                  # TODO: put `mkWrappedWithDeps` into its own file, so we can import/use it here
                  # mkWrappedWithDeps = mkWrappedWithDeps final prev;
                  mkWrappedWithDeps =
                    {
                      pkg,
                      pathsToWrap,
                      prefix-deps ? [ ],
                      suffix-deps ? [ ],
                      extraWrapProgramArgs ? [ ],
                      otherArgs ? { },
                    }:
                    let
                      prefixBinPath = prev.lib.makeBinPath prefix-deps;
                      suffixBinPath = prev.lib.makeBinPath suffix-deps;
                    in
                    prev.symlinkJoin (
                      {
                        name = pkg.name + "-wrapped";
                        paths = [ pkg ];
                        buildInputs = [ final.makeWrapper ];
                        postBuild = ''
                          cd "$out"
                          for p in ${builtins.toString pathsToWrap}
                          do
                            wrapProgram "$out/$p" \
                              --prefix PATH : "${prefixBinPath}" \
                              --suffix PATH : "${suffixBinPath}" \
                              ${builtins.toString extraWrapProgramArgs}
                          done
                        '';
                      }
                      // otherArgs
                    );
                };
              };
            })

            # (final: prev: {
            #   # fix for spotify hash mismatch, see https://github.com/NixOS/nixpkgs/issues/465676#issuecomment-3591991243
            #   spotify = prev.spotify.overrideAttrs (oldAttrs: {
            #     src =
            #       if (prev.stdenv.isDarwin && prev.stdenv.isAarch64) then
            #         prev.fetchurl {
            #           url = "https://web.archive.org/web/20251029235406/https://download.scdn.co/SpotifyARM64.dmg";
            #           hash = "sha256-0gwoptqLBJBM0qJQ+dGAZdCD6WXzDJEs0BfOxz7f2nQ=";
            #         }
            #       else
            #         oldAttrs.src;
            #   });
            # })

            # inputs.cf-engineering-nixpkgs.overlay
          ];
        };

        # Specify your home configuration modules here, for example,
        # the path to your home.nix.
        modules = [ ./hosts/hm-cf/home.nix ];

        # Optionally use extraSpecialArgs
        # to pass through arguments to home.nix
        # forward flake-inputs to module arguments
        extraSpecialArgs = {
          flake-inputs = inputs;
          system = "aarch64-darwin";
          # absolute path to this flake, i.e., to break nix's isolation
          thisFlakePath = "/Users/frath/nixos";
        };
      };

      formatter = {
        x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-tree;
        aarch64-darwin = nixpkgs.legacyPackages.aarch64-darwin.nixfmt-tree;
      };

      templates = {
        myrust = {
          description = "Template to add a flake.nix to a Cargo.toml project";
          path = ./flake-templates/myrust;
        };

        parasite-nix = {
          description = "Template to add a git-ignored `./nix-flake/flake.nix` into a directory";
          path = ./flake-templates/parasite-nix;
        };
      };
    };
}
