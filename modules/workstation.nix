# System extras shared by my Linux workstations (not hardware-specific).
{ pkgs, ... }:
{
  users.users.felix.extraGroups = [ "wireshark" ];
  # Keep user services without a login: an agent that bin/pi-mail starts over SSH would otherwise
  # end with the SSH session.
  users.users.felix.linger = true;

  # GDM copies the environment of the running user manager into a new login, also Home Manager's
  # "already loaded" guard. Without this, ~/bin is missing from PATH after logging out and in.
  # Empty instead of unset, because fish does not take over an unset from here.
  environment.extraInit = "export __HM_SESS_VARS_SOURCED=";

  services.fwupd.enable = true;

  # Records per-cgroup memory, pressure and swap; inspect a freeze with `below replay -t <time>`.
  services.below = {
    enable = true;
    compression.enable = true;
    retention.time = 14 * 24 * 3600;
    retention.size = 4 * 1024 * 1024 * 1024;
  };

  # Builders do not preempt interactive tasks on wakeup (docs/nix-daemon-scheduling.md).
  nix.daemonCPUSchedPolicy = "batch";

  programs = {
    # think it's nice together with nix-alien
    nix-ld.enable = true;

    wireshark = {
      enable = true;

      # otherwise onli cli tools (tshark, etc.) are available
      package = pkgs.wireshark;

      # allow dumping network device traffic
      dumpcap.enable = true;

      # allow dumping usb device traffic
      usbmon.enable = true;
    };
  };

  # kache host config (used by home-modules/dev-tools.nix): merges key by key with a project's
  # .kache.toml, unlike ~/.config/kache/config.toml, which a project file replaces whole.
  # Cleanup uses kache's defaults: orphaned targets go a day after their last build;
  # the 30-day unused-unit cleanup keeps everything because /home is noatime.
  # Primary checkouts' target/ still needs an occasional `cargo clean`.
  environment.etc."kache/config.toml".text = ''
    [cache]
    local_max_size = "120GiB"
    # Hourly, keep the 2 newest builds of each test binary, program and example in live
    # targets; does not need access times, unlike the unused-unit cleanup.
    auto_clean_superseded_executables = 2
    # Hermetic runs make kache compile serde and thiserror uncached. Their output then names the
    # checkout, so every other checkout and profile compiles all that depends on them (Bevy) again.
    build_script_hermetic = false
    # Absolute path: also works where PATH lacks sccache.
    fallback = "${pkgs.sccache}/bin/sccache"
  '';

  # Skip the NixOS manual and configuration.nix man page: ~1s of every rebuild's evaluation.
  documentation.nixos.enable = false;
}
