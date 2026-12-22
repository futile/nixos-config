{
  config,
  pkgs,
  lib,
  flake-inputs,
  ...
}:

let
  flakeRoot = flake-inputs.self.outPath;

  # Forced command for the SSH key of nixos-home. `serve` starts agents, which have a full shell.
  serveNixosHome = pkgs.writeShellScript "serve-nixos-home" ''
    case "$SSH_ORIGINAL_COMMAND" in
      "pi-mail serve "*) exec ${pkgs.python3}/bin/python3 ${../../bin/pi-mail} serve nixos-home ;;
      *) exec ${pkgs.python3}/bin/python3 ${../../bin/bd-remote} serve ${pkgs.my-custom-packages.beads}/bin/bd ;;
    esac
  '';
in
{
  imports =
    let
      modules = "${flakeRoot}/modules";
    in
    [
      # Include the results of the hardware scan.
      ./hardware-configuration.nix

      # nixos-hardware module
      flake-inputs.nixos-hardware.nixosModules.lenovo-thinkpad-p14s-amd-gen3

      # ZFS with common settings
      "${modules}/zfs.nix"

      # base/common system config
      "${modules}/system-base.nix"

      # use pipewire for audio
      "${modules}/audio-pipewire.nix"

      # neo layout
      "${modules}/neo-layout.nix"

      # my fonts
      "${modules}/fonts.nix"

      # docker
      "${modules}/docker.nix"

      # ausweisapp
      "${modules}/ausweisapp.nix"

      # geoclue2; location provider for gammastep
      # 2026-12-15: couldn't get this to work :(
      "${modules}/geoclue2.nix"

      # loopback-only web search backend for Pi
      "${modules}/searxng-local.nix"

      # shared workstation extras (fwupd, below, nix-ld, wireshark, kache config, ...)
      "${modules}/workstation.nix"

      # tailnet with nixos-home (SSH, later remote builds)
      "${modules}/tailscale.nix"

      # niri + noctalia (GNOME stays as fallback session)
      "${modules}/desktop-niri.nix"

      # user-configuration with home-manager
      "${modules}/home-manager.nix"

      # give me steam
      "${modules}/steam.nix"

      # hyprland
      # flake-inputs.hyprland.nixosModules.default
    ];

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.felix = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "docker"
    ];
    shell = pkgs.fish;
  };

  # Shell must also be in `/etc/shells` or it might not work
  # should be there by default, if we don't use one from another flake-input etc.
  # environment.shells = [ "${pkgs.unstable.fish}/bin/fish" ];

  # allow our user to use `nix`
  nix.settings.trusted-users = [ "felix" ];

  # home-manager configuration
  home-manager = {
    # forward system-specific arguments to home-manager
    extraSpecialArgs = {
      # absolute path to this flake, i.e., to break nix's isolation
      thisFlakePath = config.users.users.felix.home + "/nixos";
    };

    # my user config
    users.felix = ./home.nix;
  };

  # get rid of default shell aliases;
  # see also: https://discourse.nixos.org/t/fish-alias-added-by-nixos-cant-delete/19626/3
  environment.shellAliases = lib.mkForce { };

  networking = {
    hostId = "3168bba2"; # Just a unique ID (for ZFS)
    hostName = "nixos-work"; # Define your hostname.

    networkmanager = {
      enable = true;
    };

    # enable once networkmanager is updated (& whole system)
    # wireless.enable = true; # Enables wireless support via wpa_supplicant.
  };

  time = {
    # Set your time zone.
    timeZone = "Europe/Berlin";
    # timeZone = "America/Guadeloupe";
    # timeZone = "Asia/Bangkok";

    # RTC in UTC (no Windows dual-boot on this machine anymore)
    hardwareClockInLocalTime = false;
  };

  hardware.openrazer = {
    enable = true;
    users = [ "felix" ];
    # shortcut: backport of nixpkgs#576293 (install via modules_install so kmodigest emits the
    # `.ko.cer` files aggregateModules now requires); drop once it reaches nixos-unstable.
    packages.kernel = config.boot.kernelPackages.openrazer.overrideAttrs (old: {
      makeFlags = old.makeFlags ++ [
        "INSTALL_MOD_PATH=${placeholder "out"}"
        "INSTALL_MOD_DIR=kernel/drivers/hid"
        "INSTALL_MOD_STRIP=1"
        "DEPMOD=true"
      ];
      installTargets = [ "modules_install" ];
      installFlags = [
        "-C"
        "${config.boot.kernelPackages.kernel.dev}/lib/modules/${config.boot.kernelPackages.kernel.modDirVersion}/build"
        "M=$(PWD)/driver"
      ];
      # empty string makes stdenv fall back to its default (make-based) installPhase
      installPhase = "";
      postInstall = ''
        RAZER_MOUNT_OUT="$out/bin/razer_mount"
        RAZER_RULES_OUT="$out/etc/udev/rules.d/99-razer.rules"
        install -m 644 -v -D install_files/udev/99-razer.rules $RAZER_RULES_OUT
        install -m 755 -v -D install_files/udev/razer_mount $RAZER_MOUNT_OUT
        substituteInPlace $RAZER_RULES_OUT \
          --replace razer_mount $RAZER_MOUNT_OUT \
          --replace plugdev openrazer
        substituteInPlace $RAZER_MOUNT_OUT \
          --replace /usr/bin/logger ${pkgs.util-linux}/bin/logger \
          --replace chgrp ${pkgs.coreutils}/bin/chgrp \
          --replace "PATH='/sbin:/bin:/usr/sbin:/usr/bin'" "" \
          --replace plugdev openrazer
      '';
    });
  };

  boot = {
    # Use the systemd-boot EFI boot loader.
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;

    # ZFS unlock at boot time
    zfs.requestEncryptionCredentials = true;

    # 2025-12-24 USB wifi stick "Archer TX10UB Nano" requires at least this kernel for wifi to work
    # 2026-01-05 That wifi stick isn't working anyway, even with 6.17, but let's try 6.18 -> no zfs yet
    # 2026-01-30 6.18 still no zfs
    # 2026-05: linuxPackages_latest (7.3) broke zfs 2.4.4; track newest zfs-compatible kernel instead
    kernelPackages = pkgs.lib.my.latestZfsCompatibleKernelPackages config.boot.zfs.package;

    # Suspend sometimes hangs freezing user.slice while a process waits on an unanswered
    # FUSE request (likely rclone gdrive with Wi-Fi going down), see systemd/systemd#37590.
    # After this many seconds the kernel aborts the whole FUSE connection (mount dies with
    # ENOTCONN), so the freeze can finish. Applies to mounts created after the sysctl is set.
    kernel.sysctl."fs.fuse.max_request_timeout" = 10;

    # tuned's performance profile sets 10, which made reclaim drop program code instead of
    # swapping (desktop livelock 2026-12-12, nixos-mhz). tuned re-applies sysctl.d after its
    # profile (reapply_sysctl), so this wins in every power mode.
    kernel.sysctl."vm.swappiness" = 80;

    # The default ARC limit (~all RAM) makes builds push the desktop into swap before
    # ZFS shrinks the cache. The ARC sits outside every cgroup and shrinks slowly, so at
    # 8 GiB a full test build already swapped app.slice out; 4 GiB leaves room for
    # background-build.slice's MemoryHigh (home.nix).
    kernelParams = [
      "zfs.zfs_arc_max=${toString (4 * 1024 * 1024 * 1024)}"
      # Compressed RAM cache in front of the swap partition (zstd is the kernel default);
      # the shrinker writes cold compressed pages on to disk.
      "zswap.enabled=1"
      "zswap.shrinker_enabled=1"
    ];
  };

  # MGLRU thrashing protection: when the last second's working set no longer fits, OOM-kill
  # instead of evicting it (the default 0 let builds livelock the desktop, nixos-mhz).
  # Builds raise their oom_score_adj (custom-packages/cargo-build-slice.nix), so they are the victims.
  systemd.tmpfiles.rules = [ "w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000" ];

  # memory.low/memory.min only protect up to the ancestors' effective protection, so the
  # chain down to the user manager needs them for app.slice/session.slice (home.nix) to work.
  # MemoryMin matches app.slice's: build bursts breached its best-effort MemoryLow.
  systemd.slices.user.sliceConfig = {
    MemoryLow = "9G";
    MemoryMin = "6G";
  };
  systemd.slices."user-" = {
    overrideStrategy = "asDropin";
    sliceConfig = {
      MemoryLow = "9G";
      MemoryMin = "6G";
    };
  };
  systemd.services."user@".serviceConfig = {
    MemoryLow = "9G";
    MemoryMin = "6G";
    # Merges with upstream `pids memory cpu`; lets home.nix pin background-build.slice
    # (docs/background-build-cpuset.md). Applies after reboot.
    Delegate = "cpuset";
  };

  i18n.inputMethod = {
    type = "ibus";
  };

  services = {
    # Enable the X11 windowing system.
    xserver = {
      enable = true;

      # fast(er) key repeat
      # seem not to work!
      autoRepeatDelay = 190;
      autoRepeatInterval = 30;
    };

    displayManager = {
      # Enable gdm & GNOME 3 Desktop Environment.
      gdm.enable = true;

      # disabling this for now, not using it anyway.
      # windowManager.qtile.enable = true;

      # because we have encrypted ZFS, and thus already enter a password during boot
      autoLogin = {
        # disabled because I think it broke my graphical session, see https://github.com/NixOS/nixpkgs/issues/103746
        # 2025-10-19: testing enabling, should be fixed: https://github.com/NixOS/nixpkgs/issues/103746#issuecomment-3419081665
        enable = true;
        user = "felix";
      };
    };

    desktopManager = {
      # mutter 51 dropped org.gnome.mutter.experimental-features; fractional scaling is default.
      gnome.enable = true;
    };

    # Enable touchpad support (enabled default in most desktopManager).
    libinput.enable = true;

    udev = {
      packages = with pkgs; [ gnome-settings-daemon ];

      extraRules = ''
        # Switch Realtek USB Wi-Fi/Bluetooth dongles out of driver-CD mode.
        ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0bda", ATTR{idProduct}=="1a2b", RUN+="${pkgs.usb-modeswitch}/bin/usb_modeswitch -v 0bda -p 1a2b --std-eject"
      '';
    };

    ollama = {
      # 2026-06-16 tried it out, but my GPU is so shit, no reason to keep this running (:
      enable = false;

      package = pkgs.ollama-rocm;
      openFirewall = true;

      # 2026-06-15 from https://wiki.nixos.org/wiki/Ollama#AMD_GPU_with_open_source_driver
      environmentVariables = {
        HCC_AMDGPU_TARGET = "gfx1035"; # used to be necessary, but doesn't seem to anymore
        OLLAMA_IGPU_ENABLE = "1";
      };
      # results in environment variable "HSA_OVERRIDE_GFX_VERSION=10.3.0"
      rocmOverrideGfx = "10.3.0";
    };
  };

  # List packages installed in system profile. To search, run:
  # $ nix search wget
  environment.systemPackages = with pkgs; [
    pkgs.fish # for the same reason it's also in `environment.shells`

    wget
    bash
    vim-full
    coreutils
    git
    rsync
    perf
    dconf-editor
    adwaita-icon-theme

    # how to declaratively configure dconf/gnome extensions:
    # https://github.com/willmcpherson2/willos/blob/a6fe74f71886c18a08de16a348e66b08f4e0debf/will/home.nix#L206-L225

    gnomeExtensions.appindicator
    gnomeExtensions.pop-shell
    #    gnomeExtensions.pop-launcher-super-key
    gnomeExtensions.vitals
    # gnomeExtensions.topicons-plus # package broken
    # hot corners in other corners than top-left (to mimic macos better)
    gnomeExtensions.custom-hot-corners-extended

    # monitoring
    lm_sensors
    cachix # just use cachix system-wide

    # for Razer mouse config
    polychromatic

    # vpn stuff
    openvpn
    networkmanager-openvpn
  ];

  programs = {
    # we like our fish-shell
    fish.enable = true;

    # Enable hyprland
    # programs.hyprland.enable = true;

    # NOTE: required for `--allow-other` with rclone, see `home-modules/desktop-gdrive.nix`
    fuse.userAllowOther = true;

    ccache = {
      enable = true;
      packageNames = [
        "linux" # build our kernel with ccache, as we have crashdump enabled, which requires compiling it ourselves
      ];
    };
  };

  my.rustSccache = {
    enable = true;
    customPackageNames = [
      "llm-wiki"
    ];
  };

  # Since we run docker on an zfs partition
  virtualisation.docker.storageDriver = "zfs";

  # Top-level stuff I keep around for reference:

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable CUPS to print documents.
  # services.printing.enable = true;

  # virtualisation.virtualbox = {
  #   host.enable = true;
  # cause too much rebuilding, also prevent using a newer kernel I think
  # host.enableExtensionPack = true;
  # };

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # Keeping this for reference
  # programs.fuse.userAllowOther = true;

  # List services that you want to enable:

  # nixos-home over the tailnet (modules/tailscale.nix, no MagicDNS). System-wide knownHosts
  # so root's nix-daemon can use it for remote builds later.
  networking.hosts."100.91.48.91" = [ "nixos-home" ];
  programs.ssh.knownHosts.nixos-home = {
    hostNames = [
      "nixos-home"
      "100.91.48.91"
    ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM9BPR1LddoSsxfg9BSMxMr1qGAj79DbicAIyzr5I42k";
  };
  # Fail fast when nixos-home is off, so Nix builds locally instead.
  programs.ssh.extraConfig = ''
    Host nixos-home
      ConnectTimeout 5
  '';

  # Remote builds on nixos-home (its nix.sshServe). Key: root-only /etc/nix/builder_ed25519,
  # created with `ssh-keygen -t ed25519 -N "" -f /etc/nix/builder_ed25519`.
  nix.distributedBuilds = true;
  nix.settings.builders-use-substitutes = true;
  # Local builds take the overflow once nixos-home is full; the default (one per thread)
  # would start up to 16 of them, each using all threads.
  nix.settings.max-jobs = 3;
  nix.buildMachines = [
    {
      hostName = "nixos-home";
      protocol = "ssh-ng";
      sshUser = "nix-ssh";
      sshKey = "/etc/nix/builder_ed25519";
      system = "x86_64-linux";
      # Each job may use all 8 threads and one rustc can take 10 GiB of the 31 GiB RAM.
      maxJobs = 2;
      supportedFeatures = [
        "benchmark"
        "big-parallel"
        "kvm"
        "nixos-test"
      ];
    }
  ];

  # SSH only over the tailnet, and only for `bd` and `pi-mail` on nixos-home.
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];
  users.users.felix.openssh.authorizedKeys.keys = [
    # felix@nixos-home; `restrict` and the forced command leave it nothing but serveNixosHome.
    ''restrict,from="100.91.48.91",command="${serveNixosHome}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBRKtSMSita/h131pBQjVL3jDLaqE3khNx0g3dDrQGIj nixos@home''
  ];

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ 8080 ]; # this worked :)
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "23.05"; # Did you read the comment?
}
