# niri compositor with the noctalia shell. GNOME stays enabled per host as a fallback session.
# Pair with home-modules/niri.nix.
{
  lib,
  flake-inputs,
  system,
  ...
}:
{
  programs.niri.enable = true;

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

  services.blueman.enable = true;

  environment.systemPackages = [ flake-inputs.noctalia.packages.${system}.default ];
}
