{
  config,
  pkgs,
  lib,
  flake-inputs,
  ...
}:

let
  flakeRoot = flake-inputs.self.outPath;
in
{
  imports =
    let
      modules = "${flakeRoot}/modules";
    in
    [
      # Include the results of the hardware scan.
      ./hardware-configuration.nix

      # ZFS with common settings
      "${modules}/zfs.nix"

      # base/common system config
      "${modules}/system-base.nix"

      # use pipewire for audio
      "${modules}/audio-pipewire.nix"

      # neo layout
      # see below
      # "${modules}/neo-layout.nix"

      # my fonts
      "${modules}/fonts.nix"

      # docker
      "${modules}/docker.nix"

      # ausweisapp
      "${modules}/ausweisapp.nix"

      # geoclue2; location provider for gammastep
      "${modules}/geoclue2.nix"

      # loopback-only web search backend for Pi
      "${modules}/searxng-local.nix"

      # shared workstation extras (fwupd, below, nix-ld, wireshark, kache config, ...)
      "${modules}/workstation.nix"

      # tailnet with nixos-work (sshd below is reachable only through it)
      "${modules}/tailscale.nix"

      # niri + noctalia (GNOME stays as fallback session)
      "${modules}/desktop-niri.nix"

      # user-configuration with home-manager
      "${modules}/home-manager.nix"

      # give me steam (wanna try PD2)
      "${modules}/steam.nix"

      # cosmic desktop - https://github.com/lilyinstarlight/nixos-cosmic
      # causing too much rebuilding for now.
      # flake-inputs.nixos-cosmic.nixosModules.default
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

  # console keymap
  # while I still use my other keyboard for my zfs boot pw
  console.keyMap = "de";

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "de,de";
    # no neo by default, since I'm using my Glove80 now, which encodes
    # its layout via firmware, which is currently basic on regular `de`
    variant = "nodeadkeys,neo";
    # xkbOptions = "grp:menu_toggle"; # 'menu_toggle' -> context-menu key
  };

  # Shell must also be in `/etc/shells` or it might not work
  # should be there by default, if we don't use one from another flake-input etc.
  # environment.shells = [ "${pkgs.fish}/bin/fish" ];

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

  # we like our fish-shell
  programs.fish.enable = true;
  networking = {
    hostId = "6adc5431"; # Just a unique ID (for ZFS)
    hostName = "nixos-home"; # Define your hostname.
    # NetworkManager (modules/desktop-niri.nix) handles eno1 and wifi.
  };

  # Power saving of the Wi-Fi driver off: does not prevent the fault below, but may make it rarer.
  boot.extraModprobeConfig = "options rtl8192ee fwlps=0 ips=0 aspm=0";

  # Reloads the Wi-Fi driver when the router answers slowly; only that clears the fault (nixos-bc1).
  # `journalctl -u wifi-watchdog` shows how often it happens.
  systemd.services.wifi-watchdog = {
    description = "Reload the rtl8192ee Wi-Fi driver when it becomes slow";
    wantedBy = [ "multi-user.target" ];
    after = [ "NetworkManager.service" ];
    path = [
      pkgs.iproute2
      pkgs.iputils
      pkgs.kmod
      pkgs.networkmanager
    ];
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 -u ${../../scripts/wifi-watchdog}";
      # In case it was stopped between unloading and loading.
      ExecStopPost = "${pkgs.kmod}/bin/modprobe rtl8192ee";
      Restart = "on-failure";
      RestartSec = "30s";
    };
  };

  time = {
    # Set your time zone.
    timeZone = "Europe/Berlin";
    # For dualbooting with Windows
    hardwareClockInLocalTime = true;
  };

  boot = {
    # Use the systemd-boot EFI boot loader.
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;

    # ZFS unlock at boot time
    zfs.requestEncryptionCredentials = true;

    # enable booting into a crashDump kernel when my system panics/hangs
    # this causes recompilation, don't want/need it currently
    # boot.crashDump.enable = true;

    # newest kernel the current ZFS supports (same as nixos-work)
    kernelPackages = pkgs.lib.my.latestZfsCompatibleKernelPackages config.boot.zfs.package;
  };

  # because we have encrypted ZFS, and thus already enter a password during boot
  # (the old getty@tty1 workaround is no longer needed, see
  # https://github.com/NixOS/nixpkgs/issues/103746#issuecomment-3419081665)
  services.displayManager.autoLogin = {
    enable = true;
    user = "felix";
  };

  # GNOME and niri are Wayland-only; X11 apps run through XWayland.
  # Still needed for `services.xserver.videoDrivers` (nvidia, hardware-configuration.nix).
  services.xserver.enable = true;

  # Enable gdm & GNOME 3 Desktop Environment.
  services.desktopManager = {
    gnome.enable = true;
  };

  services.displayManager = {
    gdm = {
      enable = true;
      # GNOME 50 removed the X11 session; key repeat is set via dconf in home.nix.
    };
  };

  # enable cosmic desktop
  # services.desktopManager.cosmic.enable = true;

  # cosmic greeter; doesn't allow gnome session I think, but works with cosmic.
  # services.displayManager.cosmic-greeter.enable = true;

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
    dconf-editor
    adwaita-icon-theme
    gnomeExtensions.appindicator
    gnomeExtensions.pop-shell
    # gnomeExtensions.pop-launcher-super-key # gone :(
    gnomeExtensions.vitals
    # gnomeExtensions.topicons-plus # package broken

    # monitoring
    lm_sensors
    nvtop
    cachix # just use cachix system-wide

    # vpn stuff
    openvpn
    networkmanager-openvpn

    # for steam etc.
    protontricks

    # for gaming
    # tried installing Battle.net, but didn't work
    # lutris
    # umu-launcher
    # vulkan-tools
  ];

  # for Battle.net installation, but didn't get it to work in the end
  # networking.extraHosts = ''
  #   127.0.0.1 localhost.localdomain
  # '';

  services.udev.packages = with pkgs; [ gnome-settings-daemon ];

  # NOTE: required for `--allow-other` with rclone, see `home-modules/desktop-gdrive.nix`
  programs.fuse.userAllowOther = true;

  # enable opentabletdriver (for osu-lazer); see https://opentabletdriver.net/Wiki/Install/Linux#nixos
  hardware.opentabletdriver.enable = true;

  # Since we run docker on an zfs partition
  virtualisation.docker.storageDriver = "zfs";

  programs.ccache = {
    enable = true;
    packageNames = [
      "linux" # build our kernel with ccache, as we have crashdump enabled, which requires compiling it ourselves
    ];
  };

  # Top-level stuff I keep around for reference:

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Enable CUPS to print documents.
  services.printing = {
    enable = true;
    drivers = [ pkgs.samsung-unified-linux-driver ];
  };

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

  # SSH only over the tailnet (modules/tailscale.nix); nixos-home also has a global IPv6 address.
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

  # Remote builder for nixos-work: user nix-ssh may only run `nix-daemon --stdio`.
  nix.sshServe = {
    enable = true;
    protocol = "ssh-ng";
    write = true;
    trusted = true;
    # root-only /etc/nix/builder_ed25519 on nixos-work
    keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP4BhhFS/pCgbqOEfXgxfsZPFlFcKrPBLOqZFdzmLpDi nixos-work nix builder"
    ];
  };
  # The laptop, for `bd` (home.nix) and bin/pi-mail; it accepts nothing else over SSH.
  networking.hosts."100.75.20.74" = [ "nixos-work" ];
  programs.ssh.knownHosts.nixos-work.publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOKSqjTxhmBkbWg4UV2JnNZ20vYbal5qlImGfxZl5qR5";
  programs.ssh.extraConfig = ''
    Host nixos-work
      ConnectTimeout 5
  '';

  users.users.felix.openssh.authorizedKeys.keys = [
    # nixos-work
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILmnswdK4OFT3sdyWoqVKCbJeXmSeLRp+B+WZGQHg1VI felixm.rath@gmail.com"
  ];

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "20.09"; # Did you read the comment?

}
