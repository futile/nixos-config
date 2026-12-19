{
  pkgs,
  config,
  thisFlakePath,
  flake-inputs,
  system,
  ...
}:
{
  imports = [ ./spicetify.nix ];

  home = {
    packages =
      # packages from stable
      (with pkgs; [
        # misc
        python3 # just for a quick shell, math etc.
        pdfarranger # create PDF file from multiple images/PDFs (very nice!!)

        # office apps (replaced LibreOffice). gridcraft: 2026-10-23 not yet cached, use to check:
        # `nix path-info --store https://cache.nixos.org "$(nix eval --raw github:nixos/nixpkgs/nixpkgs-unstable#gridcraft.outPath)" &>/dev/null && echo cached || echo "not cached"`
        nixpkgs-unstable.gridcraft
        nixpkgs-unstable.wordcraft
        nixpkgs-unstable.soundcraft
        nixpkgs-unstable.deckcraft
        nixpkgs-unstable.pdfcraft
        nixpkgs-unstable.photocraft

        # music/sound/video (Spotify comes from ./spicetify.nix)
        pavucontrol

        # nix tools, so I can do some nixpkgs-stuff if I want to
        nix-prefetch-git
        nix-prefetch-github
        nixpkgs-review
        hydra-check
        nixpkgs-fmt
        nix-diff
        nix-update # the good, interactive one

        # image editing
        # inkscape
        # gimp

        # screenshots
        kdePackages.spectacle
        lumine-capture

        # organization/todos etc.
        # obsidian

        # useful gui tools
        # wofi
        nomacs

        # useful cmdline-tools
        just
        dtrx
        tokei
        unzip
        usbutils
        onefetch
        tree

        # LLMs expect this to always be there
        bc

        # to switch usb wifi adapater from "CD mode" to wifi mode
        usb-modeswitch
        usb-modeswitch-data

        # not using this/these atm
        # magic-wormhole-rs
        # magic-wormhole

        trippy
        lazygit
        tmux
        lazydocker
        dig
        smartmontools

        # `tealdeer` is a faster reimplementation of `tldr`
        # tldr
        tealdeer

        jq
        dyff # semantic yaml diffing
        kondo # for cleaning (old) build artifacts, cache folders etc. interactively
        libtree # for checking nested deps for Nix builds etc.
        duf # (much) better du & df

        # system(d) management
        systemctl-tui # TUI for systemd services
        # systemdgenie # GUI for systemd services # 2025-10-18: currently broken, see
        qjournalctl # GUI for journal viewing & filtering
        # ksystemlog # seems very cool, but sadly seems to not work without more/full KDE

        # development
        ast-grep # structural code search/rewrite
        conda
        sublime-merge
        # dbeaver-bin
        scala-cli
        # earthly
        oils-for-unix

        # cargo tools
        cargo-udeps
        # cargo-feature # broken it seems
        # cargo-audit # broken for now due to Rust 1.80/`time`-lib fallout, should (?) be fixed by v0.20.1 soon

        # working with rustc's `-Zself-profile` output: https://github.com/rust-lang/measureme
        # 2026-03-30 fails to build due to `deny(warnings)`
        # measureme

        # debugging stuff for hardware video accel
        # gpu-viewer
        # glxinfo

        # stuff I don't use atm
        # vscode
        # zellij
        # xsettingsd
        # lxappearance
        # nitrogen
        # procs # TODO move config from `nixos-home:~/.config/procs/config.toml` into this repo # stable, because fish completion on unstable is broken
        # sshuttle
        # valgrind
        # tilix

      ])
      ++
      # packages from other sources/nixpkgs branches
      [
        # currently broken?
        # flake-inputs.nix-alien.packages.${system}.nix-alien

        flake-inputs.isd.packages.${system}.default
      ];

    file = {
      ".npmrc".source = config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/npmrc";
      ".cargo/config.toml".source =
        config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/cargo/config.toml";
    };

    sessionPath = [ "$HOME/.npm-packages/bin" ];

    pointerCursor = {
      enable = true;

      gtk.enable = true;
      x11.enable = true;

      package = pkgs.my-custom-packages.phinger-cursors-extended;
      name = "phinger-cursors-light-extended";

      size = 64;
    };
  };

  # at the time of writing: for pointerCursor.gtk.enable
  gtk = {
    enable = true;

    # 2026-03-30 adapting new default value
    gtk4.theme = null;
  };
}
